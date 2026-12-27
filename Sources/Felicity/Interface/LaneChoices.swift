import SwiftUI
import simd

extension Arm {
    var compassIndex:Int {
        (Int((atan2(outward.x,-outward.y)*4/Float.pi).rounded())+8)%8
    }
    var compassName:String {
        ["arriveN","arriveNE","arriveE","arriveSE","arriveS","arriveSW","arriveW","arriveNW"][compassIndex]
    }
}

struct LaneRibbon:View {
    let s:Studio
    let style:Section
    let selected:Int
    let rule:Control?
    let inbound:Arm?
    let node:Junction?
    let select:(Int)->Void
    init(_ s:Studio,_ style:Section,_ selected:Int,rule:Control?=nil,
         inbound:Arm?=nil,node:Junction?=nil,select:@escaping(Int)->Void){
        self.s=s;self.style=style;self.selected=selected;self.rule=rule
        self.inbound=inbound;self.node=node;self.select=select
    }
    private func cell(_ i:Int)->some View {
        let kind=style.role(i)
        let on=i==selected
        let flow=style.flow(i,rule:rule)
        let hue=kind.busway ? StudioPalette.coral:kind.cycleFacility ? StudioPalette.meadow:StudioPalette.aqua
        let name=s.text(kind.rawValue)+"  \(i+1)"
        let turns=inbound.flatMap{node?.defaultsForLane($0.id.end(i))}
        return Button {select(i)}label:{
            VStack(spacing:4){
                HStack(spacing:3) {
                    Image(systemName:kind.icon).font(.system(size:11,weight:.medium))
                    Text("\(i+1)").instrument(12)
                }
                HStack(spacing:1){
                    if let turns,!turns.isEmpty{
                        ForEach(Maneuver.allCases.filter{turns.permits($0)},id:\.self){turn in
                            Image(systemName:turn.icon)
                        }
                    }else{
                        Image(systemName:flow==0 ? "xmark":flow>0 || inbound != nil ? "arrow.up":"arrow.down")
                    }
                }.font(.system(size:12,weight:.bold))
            }.frame(minWidth:36,maxWidth:.infinity,minHeight:45)
        }.buttonStyle(TouchPoint(on:on,hue:hue,radius:7)).help(name)
            .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected:[])
    }
    var body:some View {
        let indices=inbound.map{JunctionBuilder.lanes($0,incoming:true)} ?? Array(0..<style.count)
        if !indices.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                HStack{
                    Text(s.text(inbound==nil ? "activeLane":"laneInput")).instrument(11).foregroundStyle(dim)
                    Spacer()
                    if indices.contains(selected) {
                        Text(s.text(style.role(selected).rawValue)+"   \(selected+1)").instrument(12)
                    }
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:min(6,indices.count)),spacing:4) {
                    ForEach(indices,id:\.self){i in cell(i)}
                }
            }
        }
    }
}

struct SpeedDial:View {
    let s:Studio
    let name:String
    let speed:Int
    let fallback:Int
    var maxSpeed=160
    let update:(Int)->Void
    @State private var drag:Int?
    private var shown:Int {drag ?? (speed==0 ? fallback:speed)}
    private var upper:Int {max(5,maxSpeed)}
    private func commit(_ limit:Int){
        drag=nil
        if speed != limit {update(limit)}
    }
    var body:some View {
        HStack(spacing:11) {
            Text(SpeedUnit.metric.label(shown)).font(.system(size:shown<100 ? 17:14,weight:.black,design:.rounded))
                .monospacedDigit().foregroundStyle(Color.black).frame(width:43,height:43)
                .background(.white,in:Circle()).overlay{Circle().strokeBorder(Color(red:0.86,green:0.13,blue:0.11),lineWidth:4.6)}
                .accessibilityLabel(s.text(name)+" "+SpeedUnit.metric.label(shown)+" km/h")
            VStack(spacing:3) {
                HStack(spacing:7){
                    Text(s.text(name)).instrument(11.6).foregroundStyle(dim)
                    Spacer()
                    Button{commit(0)}label:{
                        Text(s.text("autoLane")).instrument(11).padding(.horizontal,8).frame(height:23)
                    }.buttonStyle(TouchPoint(on:speed==0 && drag==nil,hue:accent,radius:7))
                }
                HStack(spacing:6){
                    Button{commit(clamp(shown-5,5,upper))}label:{Image(systemName:"minus.circle.fill").font(.system(size:14))}
                        .buttonStyle(.plain).disabled(shown<=5).accessibilityLabel("−5 km/h")
                    Slider(value:Binding(get:{Double(clamp(shown,5,upper))},set:{drag=Int($0)}),
                           in:5...Double(upper),step:5,onEditingChanged:{editing in
                        if !editing,let drag {commit(drag)}
                    }).controlSize(.small).tint(accent).accessibilityLabel(s.text(name))
                    Button{commit(clamp(shown+5,5,upper))}label:{Image(systemName:"plus.circle.fill").font(.system(size:14))}
                        .buttonStyle(.plain).disabled(shown>=upper).accessibilityLabel("+5 km/h")
                }
            }
        }.padding(.vertical,3).onChange(of:speed){_,_ in drag=nil}
    }
}

struct SignalApproach:View {
    let s:Studio
    let node:Junction
    let source:LaneEnd
    private var approaches:[Arm]{
        node.arms.filter{!JunctionBuilder.lanes($0,incoming:true).isEmpty}
            .sorted{$0.compassIndex==$1.compassIndex ? $0.id<$1.id:$0.compassIndex<$1.compassIndex}
    }
    private func side(_ a:Arm)->some View {
        let label=s.text(a.compassName)
        let selected=a.id==source.arm
        return Button{
            let lane=JunctionBuilder.lanes(a,incoming:true)
            if let k=lane.first(where:{a.style.role($0) == .drive}) ?? lane.first {s.portClick(a.id.end(k))}
        }label:{
            VStack(spacing:4){
                Image(systemName:"arrow.down").rotationEffect(.degrees(Double(a.compassIndex)*45))
                    .font(.system(size:14,weight:.semibold)).frame(height:18)
                Text(label).instrument(11.5)
                Text("#\(a.road)").instrument(10,weight:.medium).opacity(0.79)
            }.frame(maxWidth:.infinity,minHeight:60)
        }.buttonStyle(TouchPoint(on:selected,hue:StudioPalette.amber))
            .accessibilityLabel(label+" #\(a.road)").accessibilityAddTraits(selected ? .isSelected:[])
    }
    var body:some View {
        let items=approaches
        VStack(alignment:.leading,spacing:7){
            HStack{
                Text(s.text("arrivalApproach")).instrument(11.6).foregroundStyle(dim)
                Spacer()
                Text(s.text(s.director.page == .turns ? "chooseThenConnect":s.director.page == .prioritySigns ? "primaryStop":"signalsForApproach"))
                    .instrument(11,weight:.medium).foregroundStyle(dim)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:max(1,min(4,items.count))),spacing:5){
                ForEach(items,id:\.id){a in side(a)}
            }
            if let a=items.first(where:{$0.id==source.arm}),s.director.page == .turns {
                LaneRibbon(s,a.style,source.lane,rule:s.city.town.rules[a.road],inbound:a,node:node){k in s.portClick(a.id.end(k))}
            }
        }
    }
}
