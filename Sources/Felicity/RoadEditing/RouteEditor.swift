import SwiftUI
import simd

struct GradeInput {
    var datum:ElevationReference = .relativeTerrain
    var height:Float=0
    var grade:Float=0
    var elevation:Float=0
    var form:Formation = .followGrade
    var level:PickLevel = .visibleRoad
    static func suggested(_ section:Section)->GradeInput {
        var input=GradeInput()
        input.height=section.elevation
        switch section.profile {
        case .tunnel:
            input.form = .coveredBore
            if section.elevation==0 {input.height = -12}
        case .bridge:
            input.form = .manualDeck
            if section.elevation==0 {input.height=10}
        case .quay:input.form = .retainingFace
        case .automatic,.grade:break
        }
        return input
    }
    func point(_ p:V2,in land:Land,after start:SurveyStake?)->V3 {
        var h=land.h(p)+0.32
        switch datum {
        case .relativeTerrain:h+=height
        case .absoluteDatum:h=elevation
        case .holdLevel:h=start?.point.y ?? h
        case .gradePercent:if let start {h=start.point.y+distance(start.point.plane,p)*grade*0.01}
        }
        return xyz(p,h)
    }
}

extension Studio {
    var usingProfile:Bool {tool == .road && mode == .engineered}
    func profilePointer(_ p:V2,_ screen:V2,_ size:V2,bypass:Bool) {
        let lens=Projection(camera:city.rig.camera,size:size)
        let land=city.land,net=built.net
        let enabled=bypass ? []:snaps
        let near=clamp(city.rig.camera.range*0.015,3,29)
        let snap=Surveyor.snap(p,from:alignment.stakes.last?.point.plane,enabled:enabled.subtracting([.node]),plan:city.plan,net:net,land:land,tolerance:near)
        var point=SurveyStake(point:gradeInput.point(snap.p,in:land,after:alignment.stakes.last),incoming:gradeInput.form)
        var guide=Draft(cursor:snap.p,guides:snap.guides,active:snap.active)
        let drag=dragHandle.flatMap{alignment.stakes.indices.contains($0) ? $0:nil}
        if let drag {
            let original=alignment.stakes[drag]
            point.point.y=original.point.y;point.incoming=original.incoming
        }
        if enabled.contains(.node),let target=net.editMark(p,plan:city.plan,land:land,level:gradeInput.level,
                       magnet:near,view:lens,cursor:screen),let projected=lens.point(target.point),
                       distance(screen,projected)<(target.snapped ? 23:15) {
            point.point=target.point;point.host=target.road
            guide.active=[.node];guide.guides=[];guide.dots=[target.point]
        }
        guide.cursor=point.point.plane;guide.stake=point
        var trial=alignment
        if let drag {
            trial.stakes[drag]=point;alignment=trial
        }else if trial.stakes.last.map({distance($0.point.plane,point.point.plane)>=6}) ?? true {
            trial.stakes.append(point)
        }
        previewAlignment(trial,guide)
    }
    func previewAlignment(_ proposal:EngineeredRoute,_ raw:Draft=Draft()){
        draftID &+= 1
        var guide=raw
        guide.profileProposal=proposal
        if proposal.stakes.count>=2 {
            guide.paths=[proposal.stakes.map(\.point)]
            queuePreview([],guide)
        }else{
            discardPreview();draft=guide
        }
    }
    func appendStake(double:Bool){
        if double && alignment.stakes.count>=2 {buildProfile();return}
        guard let next=draft.stake,alignment.stakes.count<128 else{return}
        if let prior=alignment.stakes.last,distance(prior.point.plane,next.point.plane)<6 {return}
        alignment.stakes.append(next);selectedStake=nil
        previewAlignment(alignment,Draft(cursor:next.point.plane))
    }
    func removeStake(){
        guard !alignment.stakes.isEmpty else{cancel();return}
        alignment.stakes.remove(at:selectedStake ?? alignment.stakes.count-1)
        selectedStake=nil;dragHandle=nil
        previewAlignment(alignment)
    }
    func offsetStake(_ delta:Float){
        if let i=selectedStake,alignment.stakes.indices.contains(i) {
            alignment.stakes[i].point.y=clamp(alignment.stakes[i].point.y+delta,-180,298)
            alignment.stakes[i].host=nil
            previewAlignment(alignment)
        }else{
            switch gradeInput.datum {
            case .holdLevel:break
            case .gradePercent:gradeInput.grade=clamp(gradeInput.grade+delta,-11,11)
            case .relativeTerrain:gradeInput.height=clamp(gradeInput.height+delta,-120,120)
            case .absoluteDatum:gradeInput.elevation=clamp(gradeInput.elevation+delta,-180,298)
            }
            refreshNeeded=true
        }
    }
    func buildProfile(){
        guard alignment.valid,!busy else{toast("needStakes");return}
        commitLarge([])
    }
    func selectStake(_ index:Int?) {
        selectedStake=index
        if index != nil {previewAlignment(alignment)}
    }
    func editFormation(_ form:Formation){
        if let i=selectedStake,i>0,alignment.stakes.indices.contains(i){
            alignment.stakes[i].incoming=form;previewAlignment(alignment)
        }else{
            gradeInput.form=form
            refreshNeeded=true
        }
    }
}

/// Ground and vertical alignment share one station axis. Exaggerate only
/// the vertical scale, label the elevations in world metres.
struct VerticalSection:View {
    var guide:[V3]
    var ground:Land
    var body:some View {
        Canvas{ctx,size in
            guard guide.count>=2 else{return}
            let axis=Chainage(guide)
            let elevations=guide.map{ground.h($0.plane)}
            let lo=min(elevations.min()!,guide.map(\.y).min()!)-3
            let hi=max(elevations.max()!,guide.map(\.y).max()!)+3
            func place(_ i:Int,_ h:Float)->CGPoint {
                CGPoint(x:8+CGFloat(axis.stations[i]/max(axis.length,1))*(size.width-16),
                        y:5+CGFloat((hi-h)/(hi-lo))*(size.height-10))
            }
            var line=Path(),land=Path()
            land.move(to:CGPoint(x:8,y:size.height))
            for i in guide.indices {
                land.addLine(to:place(i,elevations[i]))
                let p=place(i,guide[i].y)
                if i==0 {line.move(to:p)}else{line.addLine(to:p)}
            }
            land.addLine(to:CGPoint(x:size.width-8,y:size.height))
            ctx.fill(land,with:.color(Color.mint.opacity(0.22)))
            ctx.stroke(land,with:.color(Color.mint.opacity(0.64)),lineWidth:1.2)
            ctx.stroke(line,with:.color(StudioPalette.amber),lineWidth:2.1)
            for i in [0,guide.count-1] {
                let p=place(i,guide[i].y)
                ctx.fill(Path(ellipseIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)),with:.color(.white))
            }
        }.background(.black.opacity(0.16),in:RoundedRectangle(cornerRadius:8))
    }
}
