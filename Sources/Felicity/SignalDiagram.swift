import SwiftUI
import simd

extension SignalAspect {
    var tint:Color {
        switch self {
        case .green:accent
        case .red:Color(red:1,green:0.39,blue:0.37)
        case .amber:Color.orange
        case .off:dim
        }
    }
}
extension LaneEnd {
    var symbol:String { "#\(road) \(along>0 ? "＋":"−") · \(lane+1)" }
}
extension Maneuver {
    var icon:String {
        switch self {
        case .leftTurn:"arrow.turn.up.left"
        case .rightTurn:"arrow.turn.up.right"
        case .through:"arrow.up"
        case .turnAround:"arrow.uturn.down"
        }
    }
}
struct SignalDiagram:View {
    @ObservedObject var s:Studio
    var node:Junction
    private var blue:Color {Color(red:0.31,green:0.77,blue:1)}
    private let yellow=Color(red:1,green:0.76,blue:0.37)
    private func projection(_ p:V3,side:CGFloat)->CGPoint {
        let radius=(node.arms.compactMap{$0.mouth?.reach}.max() ?? node.span*1.8)
        let scale=Float(side)*0.41/max(5,hypot(radius,node.span))
        let v=(p-node.center).plane
        let right=s.city.rig.camera.right.plane
        return CGPoint(x:side*0.5+CGFloat(dot(right,v)*scale),y:side*0.5+CGFloat(dot(perp(right),v)*scale))
    }
    func path(_ points:[V3],side:CGFloat)->Path {
        var line=Path()
        for (i,point) in points.enumerated(){
            let q=projection(point,side:side)
            if i==0 {line.move(to:q)}else{line.addLine(to:q)}
        }
        return line
    }
    @ViewBuilder func port(_ end:LaneEnd,_ isInput:Bool,side:CGFloat)->some View {
        let source=s.director.source
        let selected=source==end
        let chosen=node.links.contains{$0.from==source && $0.to==end}
        let enabled=isInput || source.map{node.choices($0).contains(end)}==true
        let radius:CGFloat=node.arms.count>5 || node.inputs.count>10 ? 12:16
        let fill=isInput ? yellow:blue
        let tint=node.signalState(end,clock:s.city.traffic.simulationTime,rules:s.city.town.rules,sensed:s.city.traffic.detector(node))
        let location=projection(node.port(end),side:side)
        Button {s.portClick(end)}label:{
            ZStack{
                Circle().fill(selected || chosen ? fill:ink)
                Circle().stroke(isInput && tint != .off && s.director.page == .phasing ? tint.tint:fill,lineWidth:selected ? 2.8:1.7)
                Text("\(end.lane+1)").font(.system(size:radius<14 ? 8:9.5,weight:.bold)).foregroundStyle(selected || chosen ? ink:fill)
                if selected {Circle().stroke(.white,lineWidth:1).padding(-3)}
            }.frame(width:radius,height:radius).contentShape(Circle())
        }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1:0.26)
         .help(s.text(isInput ? "laneInput":"outboundLane")+" "+end.symbol)
         .accessibilityLabel(s.text(isInput ? "laneInput":"outboundLane")+" "+end.symbol)
         .position(location)
    }
    var body:some View {
        let side:CGFloat=258
        let source=s.director.source
        let program=node.program(s.city.town.rules)
        return VStack(spacing:8) {
            HStack{
                Image(systemName:"point.3.connected.trianglepath.dotted").foregroundStyle(accent)
                Text(s.text("junctionDisplay")).fontWeight(.medium)
                Spacer()
                if let program {
                    let current=program.position(at:s.city.traffic.simulationTime,clock:s.city.traffic.detector(node))
                    Circle().fill(current.color.tint).frame(width:7,height:7)
                    Text(program.heldPhase==nil ? "\(current.phase+1) · \(current.colourSeconds(program)) s":"Ⅱ · \(current.phase+1)").monospacedDigit()
                }
            }
            ZStack {
                Canvas{ctx,size in
                    let faint=Color.white.opacity(0.045)
                    for i in 1...10 {
                        let x=side*CGFloat(i)/11
                        var grid=Path()
                        grid.move(to:.init(x:x,y:0));grid.addLine(to:.init(x:x,y:side))
                        grid.move(to:.init(x:0,y:x));grid.addLine(to:.init(x:side,y:x))
                        ctx.stroke(grid,with:.color(faint),lineWidth:0.65)
                    }
                    for arm in node.arms {
                        let axis=arm.mouth?.tangent ?? arm.outward
                        let start=arm.mouth?.stop ?? (node.center.plane+arm.outward*node.span*1.8)
                        for number in 0..<arm.style.count {
                            let a=node.port(arm.id.end(number))
                            let b=xyz(start+axis*33+perp(axis)*arm.style.offset(number)*Float(arm.along),a.y)
                            ctx.stroke(path([a,b],side:side),with:.color(.white.opacity(0.105)),lineWidth:6)
                        }
                    }
                    for link in node.links {
                        let trace=path(link.points,side:side)
                        let highlight=link.from==source
                        let hue=program?.aspect(link.from.arm,node.turn(link),at:s.city.traffic.simulationTime,clock:s.city.traffic.detector(node),lane:link.from.lane)
                        let shade=(s.director.page == .phasing ? hue?.tint:nil) ?? (highlight ? accent:dim)
                        ctx.stroke(trace,with:.color(shade.opacity(highlight ? 1:0.24)),style:StrokeStyle(lineWidth:highlight ? 2.8:1,lineCap:.round))
                        if highlight && link.points.count>20 {
                            let a=projection(link.points[18],side:side),b=projection(link.points[20],side:side)
                            let turn=atan2(b.y-a.y,b.x-a.x)
                            var triangle=Path()
                            triangle.move(to:b)
                            for d:CGFloat in [-0.6,0.6] {
                                triangle.addLine(to:CGPoint(x:b.x-7*cos(turn+d),y:b.y-7*sin(turn+d)))
                            }
                            triangle.closeSubpath();ctx.fill(triangle,with:.color(.white))
                        }
                    }
                }
                ForEach(node.outputs,id:\.self){port($0,false,side:side)}
                ForEach(node.inputs,id:\.self){port($0,true,side:side)}
            }
            .frame(width:side,height:side).background(.black.opacity(0.21),in:RoundedRectangle(cornerRadius:12)).clipShape(RoundedRectangle(cornerRadius:12))
            HStack{
                Circle().fill(yellow).frame(width:8,height:8)
                Text(s.text("activeRoute"))
                if let source {Text(source.symbol).monospacedDigit()}
                Spacer()
                Circle().fill(blue).frame(width:8,height:8)
                Text(s.text("outboundLane"))
            }.font(.system(size:11)).foregroundStyle(dim)
        }.padding(14).frame(width:286).hud()
    }
}
