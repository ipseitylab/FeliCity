import SwiftUI
import simd

/// The actual surveyed ribbon stays in world space. Controls face the
/// camera, follow the road axis and expand just enough for a pointer target.
struct PermissionOverlay:View {
    @ObservedObject var s:Studio
    @ObservedObject var projection:MapProjection
    let size:CGSize
    let left:CGFloat

    private struct Layout {
        let view:Projection
        let center,across,along:V2
        let flow:Float
        let step:Float
        let selection:Int
        let start,end:Int
        let pivot:V2
        let parkingOffset:Float
        init?(_ part:AccessSection,_ screen:Projection,_ left:CGFloat,_ selected:Int,speeds:Bool,parking:Bool) {
            view=screen;selection=selected
            let size=screen.half*2
            let a=part.limits.from,b=part.limits.to
            // A distant endpoint can be outside the frustum. Place glyphs
            // by the clicked point instead of centring the camera on it.
            let m=clamp(part.at,mixF(a,b,0.17),mixF(a,b,0.83))
            let point=part.axis.point(m),t=part.axis.tangent(m)
            guard let origin=screen.point(point),let q=screen.point(point+xyz(t*1.2,0)),
                  let r=screen.point(point+xyz(perp(t)*1.2,0)),origin.x > -280,origin.y > -220,
                  origin.x<size.x+280,origin.y<size.y+220 else{return nil}
            let axis=unit(q-origin)
            let dir:Float=axis.x<0 ? -1:1
            flow=dir
            let u=axis*dir,n=perp(u)*(dot(perp(u),r-origin)>=0 ? Float(1):-1)
            along=u;across=n;pivot=origin
            let count=part.section.count
            let rows=min(count,size.y<780 ? 7:10)
            start=clamp(selected-rows/2,0,count-rows);end=start+rows
            let cols=Float(RoadUser.passageOrder.filter{part.section.domain(selected).allows($0)}.count+1)
            let columns:Float=speeds ? 5:max(4,cols,count>1 && (0..<count).contains(where:{part.section.domain($0).allows(.privateCar)}) ? 12:0)
            let extent=abs(u)*(columns/2+0.5)+abs(n)*(Float(rows)*0.56+0.5)
            let low=V2(Float(left)+4,99),high=size-V2(87,146)
            let maximum=min((high.x-low.x)/(2*extent.x),(high.y-low.y)/(2*extent.y))
            step=clamp(maximum,21,speeds ? 38:(size.y<790 ? 27:31))
            parkingOffset=clamp(dot(r-origin,n)*(part.section.half-1.8)/1.2,26,90)
            // Two kerb buttons need much less space than a matrix of lanes.
            // Slide them along the street before shifting them off its axis.
            let inset=parking ? V2(repeating:21)+abs(n)*parkingOffset:extent*step
            let minimum=simd_min(low+inset,(high+low)*0.5)
            let maximumPoint=simd_max(high-inset,(high+low)*0.5)
            let fitted=simd_clamp(origin,minimum,maximumPoint)
            let onRoad=origin+u*dot(fitted-origin,u)
            center=parking ? simd_clamp(onRoad,minimum,maximumPoint):fitted
        }
        func row(_ i:Int)->V2 {
            center+across*((Float(i)-Float(start+end-1)*0.5)*step*1.09)
        }
        func position(_ i:Int,_ j:Int,_ n:Int)->CGPoint {
            let p=row(i)+along*((Float(j)-Float(n)*0.5)*step)
            return CGPoint(x:CGFloat(p.x),y:CGFloat(p.y))
        }
    }
    private func ribbon(_ part:AccessSection,_ layout:Layout)->some View {
        Canvas{context,_ in
            func pt(_ p:V2)->CGPoint {CGPoint(x:CGFloat(p.x),y:CGFloat(p.y))}
            let amber=swatch(0xffac4e)
            let lower=part.limits.from,upper=part.limits.to
            let segments=clamp(Int(ceil(part.limits.length/3)),1,180)
            let w=part.section.half
            func strip(_ offset:Float,_ radius:Float,_ tint:Color,_ outline:Color) {
                var path=Path(),left=[V2](),right=[V2]()
                for k in 0...segments {
                    let m=mixF(lower,upper,Float(k)/Float(segments))
                    let p=part.axis.point(m),n=part.axis.normal(m)
                    guard let a=layout.view.point(p+xyz(n*(offset-radius),0.29)),
                          let b=layout.view.point(p+xyz(n*(offset+radius),0.29)) else{continue}
                    left.append(a);right.append(b)
                }
                guard left.count>=2 else{return}
                path.move(to:pt(left[0]))
                for q in left.dropFirst(){path.addLine(to:pt(q))}
                for q in right.reversed(){path.addLine(to:pt(q))}
                path.closeSubpath()
                context.fill(path,with:.color(tint))
                context.stroke(path,with:.color(outline),style:StrokeStyle(lineWidth:1.65,lineJoin:.round))
            }
            strip(0,w,amber.opacity(0.35),amber)
            if s.choosingParking {
                for side in [-1,1] {
                    guard let offset=part.kerb(side) else{continue}
                    let tint=part.parking(side) ? StudioPalette.aqua:StudioPalette.coral
                    strip(offset,0.9,tint.opacity(0.56),tint)
                }
            }else{
                let lane=layout.selection
                let scope=s.choosingSpeeds ? (s.director.editTemplate ? .speedBoth:s.director.speedScope):
                    s.director.scopeAll ? SpeedScope.speedFlow:.speedLane
                for i in 0..<part.section.count where i==lane || scope == .speedBoth ||
                    (scope == .speedFlow && part.direction(i)==part.direction(lane)) {
                    strip(part.section.offset(i),part.section.widthOfLane(i)*0.47,.white.opacity(0.24),.white.opacity(0.8))
                }
            }
            for m in [lower,upper] {
                let base=part.axis.point(m),n=part.axis.normal(m)
                guard let p=layout.view.point(base),let a=layout.view.point(base+xyz(n*w,0)),let b=layout.view.point(base-xyz(n*w,0)) else{continue}
                var cross=Path();cross.move(to:pt(a));cross.addLine(to:pt(b))
                context.stroke(cross,with:.color(.white),style:StrokeStyle(lineWidth:1.5,dash:[5,4]))
                let center=pt(p)
                let dot=Path(ellipseIn:CGRect(x:center.x-6,y:center.y-6,width:12,height:12))
                context.fill(dot,with:.color(ink))
                context.stroke(dot,with:.color(amber),lineWidth:2.6)
            }
            if distance(layout.pivot,layout.center)>32 {
                var call=Path();call.move(to:pt(layout.pivot));call.addLine(to:pt(layout.center))
                context.stroke(call,with:.color(amber),style:StrokeStyle(lineWidth:1.5,dash:[4,3]))
            }
        }.allowsHitTesting(false)
    }
    @ViewBuilder private func row(_ i:Int,_ part:AccessSection,_ layout:Layout)->some View {
        let rights=part.permission(i)
        let speeds=s.choosingSpeeds
        let users=speeds ? []:RoadUser.passageOrder.filter{part.section.domain(i).allows($0)}
        let columns=speeds ? 3:users.count
        let d=CGFloat(layout.step-3)
        let active=layout.selection==i
        let flow=part.section.flow(i,rule:part.policy)
        let positive=Float(flow)*layout.flow>0
        let angle=Angle(radians:Double(atan2(layout.along.y,layout.along.x)))
        RoundedRectangle(cornerRadius:d/2+3)
            .fill(ink.opacity(active ? 0.84:0.44))
            .overlay(RoundedRectangle(cornerRadius:d/2+3).stroke(active ? StudioPalette.amber:Color.clear,lineWidth:1.7))
            .frame(width:CGFloat(layout.step)*CGFloat(columns+1)+4,height:d+7)
            .rotationEffect(angle)
            .position(layout.position(i,1,2)).allowsHitTesting(false)
        Button{s.focusLane(i)}label:{
            VStack(spacing:0){
                Text(String(i+1)).monospacedDigit().font(.system(size:max(9,d*0.42),weight:.bold))
                Image(systemName:flow==0 ? "xmark":positive ? "arrow.right":"arrow.left")
                    .font(.system(size:d*0.35,weight:.heavy)).rotationEffect(angle)
            }.foregroundStyle(active ? StudioPalette.amber:Color.white)
                .frame(width:d,height:d).contentShape(Rectangle())
        }.buttonStyle(.plain).position(layout.position(i,0,columns))
            .help(s.text(part.section.role(i).rawValue)+" \(i+1)")
        if speeds {
            let control=SpeedControl(s:s,part:part,lane:i,diameter:d)
            Group {
                control.step(-1).position(layout.position(i,1,columns))
                control.sign.position(layout.position(i,2,columns))
                control.step(1).position(layout.position(i,3,columns))
            }.disabled(s.busy)
        }
        ForEach(Array(users.enumerated()),id:\.element){j,user in
            let allowed=rights.allowed.allows(user)
            let label="\(i+1) · "+s.text(user.rawValue)+" · "+s.text(allowed ? "accessYes":"accessNo")
            Button{s.toggleAccess(i,user)}label:{AccessDot(user:user,yes:allowed,diameter:d)}
                .buttonStyle(.plain).disabled(s.busy)
                .help(label).accessibilityLabel(label)
                .position(layout.position(i,j+1,users.count))
        }
    }
    @ViewBuilder private func kerbSigns(_ part:AccessSection,_ layout:Layout)->some View {
        ForEach([-1,1],id:\.self){side in
            let yes=part.parking(side)
            if part.kerb(side) != nil || !yes {
                let p=layout.center+layout.across*(Float(side)*layout.parkingOffset)
                let tint=yes ? swatch(0x146758):swatch(0xb13429)
                let label=s.text(side<0 ? "parkLeft":"parkRight")+" · "+s.text(yes ? "parkPermitted":"parkBanned")
                Button{s.toggleParking(side)}label:{
                    Image(systemName:yes ? "parkingsign":"nosign").font(.system(size:21,weight:.bold))
                        .foregroundStyle(.white).frame(width:38,height:38).background(tint,in:Circle())
                        .overlay(Circle().strokeBorder(.white,lineWidth:1.8)).shadow(radius:2)
                }.buttonStyle(.plain).disabled(s.busy).help(label).accessibilityLabel(label)
                    .position(x:CGFloat(p.x),y:CGFloat(p.y))
            }
        }
    }
    var body:some View {
        let view=Projection(camera:s.city.rig.camera,size:V2(Float(size.width),Float(size.height)))
        if let part=s.rightSection,let src=s.director.source,let layout=Layout(part,view,left,src.lane,speeds:s.choosingSpeeds,parking:s.choosingParking) {
            ZStack {
                ribbon(part,layout)
                if s.choosingParking {
                    kerbSigns(part,layout)
                }else if s.choosingSpeeds && s.director.editTemplate {
                    let control=SpeedControl(s:s,part:part,lane:src.lane,diameter:38)
                    VStack(spacing:4) {
                        Label(s.text(part.section.kind.rawValue),systemImage:"globe").instrument(12)
                        HStack(spacing:4){control.step(-1);control.sign;control.step(1)}
                    }.padding(7).background(ink.opacity(0.9),in:RoundedRectangle(cornerRadius:14))
                        .overlay(RoundedRectangle(cornerRadius:14).stroke(StudioPalette.aqua,lineWidth:1.5))
                        .disabled(s.busy)
                        .position(x:CGFloat(layout.center.x),y:CGFloat(layout.center.y))
                }else{
                    ForEach(layout.start..<layout.end,id:\.self){i in row(i,part,layout)}
                }
            }.frame(width:size.width,height:size.height)
        }
    }
}

