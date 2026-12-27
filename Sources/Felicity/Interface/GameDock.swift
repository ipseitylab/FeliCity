import SwiftUI
import simd

struct RoadPortrait:View,Equatable {
    let section:Section
    var body:some View{
        var thumb=section;thumb.openStrips()
        let strips=thumb.layout
        let extent=max(0.01,thumb.half)
        return Canvas {ctx,size in
            let w=size.width,h=size.height
            let ratio=min(0.72,max(0.391,CGFloat(extent/19)))
            func p(_ x:Float,_ y:CGFloat,_ z:CGFloat=0)->CGPoint {
                let u=CGFloat(x/extent)*0.5
                let k=u*ratio
                return CGPoint(x:w*(0.50+k*(1-0.11*y)+(y-0.50)*(0.961-ratio)),
                               y:h*(0.833+u*0.234-y*0.625-z))
            }
            func face(_ corners:[CGPoint],_ fill:Color){
                var shape=Path()
                shape.addLines(corners);shape.closeSubpath()
                ctx.fill(shape,with:.color(fill))
            }
            func stroke(_ a:CGPoint,_ b:CGPoint,_ tint:Color,_ thick:CGFloat,_ dash:[CGFloat]=[]){
                var path=Path();path.move(to:a);path.addLine(to:b)
                ctx.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:thick,lineCap:.butt,dash:dash))
            }
            let center=swatch(0x667884),asphalt=swatch(0x4B5966),paver=swatch(0xC5C3B7),white=Color.white.opacity(0.91)
            face([p(-extent,0),p(extent,0),p(extent,0,-0.06),p(-extent,0,-0.06)],swatch(0x38454D))
            face([p(extent,0),p(extent,1),p(extent,1,-0.06),p(extent,0,-0.06)],center)
            for item in strips {
                let k=item.strip.kind,l=item.left,r=item.right,c=item.center
                let color:Color
                let up:CGFloat
                switch k {
                case .drive:color=asphalt;up=0
                case .green:color=swatch(0x7DAB59);up=0.031
                case .sidewalk:color=paver;up=0.03
                case .brtLane:color=swatch(0xAD4633);up=0
                case .brtPlatform:color=swatch(0xB9B9AE);up=0.035
                case .bus:color=swatch(0xBB6755);up=0
                case .pierReserve:color=swatch(0xABAA9A);up=0.03
                case .nonMotor:color=swatch(0x388999);up=0
                case .parking:color=swatch(0x8294a5);up=0
                case .railTrack:color=swatch(0x82796F);up=0
                case .shoulder:color=swatch(0x878274);up=0
                }
                face([p(l,0,up),p(l,1,up),p(r,1,up),p(r,0,up)],item.strip.paint.map(swatch) ?? color)
                if up>0 {
                    face([p(l,0,up),p(r,0,up),p(r,0),p(l,0)],swatch(0x9E9D93))
                    stroke(p(r,1,up),p(r,0,up),.white.opacity(0.45),0.63)
                }
                if k == .railTrack {
                    for i in 0..<12 {
                        let t=CGFloat(i)/12
                        stroke(p(c-1.34,t),p(c+1.34,t),.black.opacity(0.48),max(0.53,w*0.009))
                    }
                    for a:Float in [-0.728,0.728] {
                        stroke(p(c+a,0),p(c+a,1),white,max(0.72,w*0.009))
                    }
                }else if k.active {
                    let tone=abs(l)<0.17 && thumb.way == .both ? StudioPalette.amber:white
                    let width=max(0.54,w*0.006)
                    stroke(p(l,0),p(l,1),tone,width,tone==white ? [h*0.072,h*0.051]:[])
                    if w>60 {
                        let sign:CGFloat=item.strip.direction<0 ? -1:1
                        let a:CGFloat=0.426
                        let tip=p(c,a+0.121*sign)
                        stroke(p(c,a-0.102*sign),tip,white,width*1.66)
                        face([tip,p(c-0.54,a+0.026*sign),p(c+0.54,a+0.026*sign)],white)
                    }
                    if r>=extent-0.15 {stroke(p(r,0),p(r,1),white,width)}
                }
            }
        }.shadow(color:.black.opacity(0.22),radius:2,y:2)
    }
}

struct DistrictTiles:View {
    var body:some View {
        Canvas {ctx,size in
            let w=size.width,h=size.height
            let colors=[StudioPalette.meadow,StudioPalette.sky,StudioPalette.amber,StudioPalette.lavender]
            func project(_ a:Int,_ b:Int,_ elevation:CGFloat)->CGPoint {
                CGPoint(x:w*(0.5+CGFloat(a-b)*0.217),y:h*(0.344+CGFloat(a+b)*0.146-elevation))
            }
            for index in 0..<4 {
                let i=index&1,j=index>>1
                let z:CGFloat=[0.188,0.122,0.012,0.048][index]
                let colour=colors[index]
                func fill(_ corners:[CGPoint],_ opacity:Double) {
                    var p=Path();p.addLines(corners);p.closeSubpath()
                    ctx.fill(p,with:.color(ink));ctx.fill(p,with:.color(colour.opacity(opacity)))
                    ctx.stroke(p,with:.color(Color.black.opacity(0.19)),lineWidth:0.67)
                }
                let a=project(i,j,z),b=project(i+1,j,z),c=project(i+1,j+1,z),d=project(i,j+1,z)
                let e=project(i+1,j,-0.057),f=project(i+1,j+1,-0.057),g=project(i,j+1,-0.057)
                fill([b,c,f,e],0.47);fill([d,c,f,g],0.73);fill([a,b,c,d],1)
            }
        }
    }
}
struct DockModel:View {
    let mode:PlayMode
    var body:some View {
        switch mode {
        case .roads:RoadPortrait(section:.preset(.avenue))
        case .construct:ModelArt("hospital-district",small:true)
        case .campuses:ModelArt("campus-rectorate",small:true,symbol:"graduationcap.fill")
        case .zone:DistrictTiles()
        case .transport:ModelArt(.rapid300,small:true)
        case .waterfront:ModelArt("marine-coastalFeeder",small:true,symbol:"ferry.fill")
        case .motors:ModelArt(.cirrus,.cityTaxi,small:true)
        case .response:ModelArt(.rescueRotor,.healthService,small:true)
        case .earth:ModelArt("park-regional",small:true)
        case .municipal:ModelArt("artMuseum-district",small:true)
        case .signals:
            HStack {
                VStack(spacing:1.8) {
                    ForEach([Color.red,.orange,accent],id:\.self){c in
                        Circle().fill(LinearGradient(colors:[c.mix(with:Color.white,by:0.5),c],
                                        startPoint:.top,endPoint:.bottom)).frame(width:6.7,height:6.7)
                            .shadow(color:c.opacity(0.73),radius:2)
                    }
                }.padding(.vertical,3.5).padding(.horizontal,4.1)
                    .background(LinearGradient(colors:[swatch(0x5a6870),swatch(0x1e2b35)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:4))
                    .overlay{RoundedRectangle(cornerRadius:4).strokeBorder(.white.opacity(0.4),lineWidth:0.77)}
            }
        default:
            Image(systemName:mode.symbol)
                .symbolRenderingMode(.palette).foregroundStyle(.white,mode.tint,mode.tint.opacity(0.68))
                .font(.system(size:22,weight:.medium))
                .shadow(color:mode.tint.opacity(0.26),radius:4,y:1)
        }
    }
}
struct DockItem:View {
    let mode:PlayMode,title:String,selected:Bool
    let width:CGFloat
    let action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action){
            VStack(spacing:0){
                DockModel(mode:mode).frame(width:min(50,width-3),height:36)
                    .scaleEffect(hover ? 1.103:1).offset(y:hover ? -2:0)
                Text(title).lineLimit(1).minimumScaleFactor(0.74)
                    .font(.system(size:11.5,weight:selected ? .bold:.medium,design:.rounded))
                    .foregroundStyle(selected ? mode.tint:StudioPalette.paper)
                    .padding(.top,3)
            }.frame(width:width,height:62)
             .background{
                let tile=RoundedRectangle(cornerRadius:12,style:.continuous)
                tile.fill(LinearGradient(colors:[mode.tint.opacity(selected ? 0.254:hover ? 0.137:0.02),
                                                 mode.tint.opacity(selected ? 0.10:0)],startPoint:.top,endPoint:.bottom))
                if selected {tile.strokeBorder(mode.tint.opacity(0.49),lineWidth:1.05)}
             }
             .overlay(alignment:.top){if selected {Capsule().fill(mode.tint).frame(width:23,height:2.5).shadow(color:mode.tint,radius:3)}}
             .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title)
         .onHover{hover=$0}.animation(.easeOut(duration:0.118),value:hover)
    }
}
@MainActor
struct GameDock:View {
    @ObservedObject var s:Studio
    let width:CGFloat
    var body:some View {
        let compact=width<1290
        let room=width-(compact ? 282:466)
        let item=min(62,max(41,floor((room-78)/CGFloat(PlayMode.allCases.count))))
        ZStack(alignment:.bottom) {
            HStack(alignment:.bottom){
                TimeControls(s:s,compact:compact)
                Spacer()
                DemandControls(s:s,compact:compact)
            }.padding(.bottom,3)
            HStack(spacing:3) {
                ForEach(PlayMode.allCases,id:\.self){m in
                    if m == .transport || m == .response || m == .earth {Divider().frame(height:31).padding(.horizontal,4)}
                    DockItem(mode:m,title:s.text(m.label),selected:s.activity==m && s.panel,width:item) {s.openActivity(m)}
                }
            }.padding(.horizontal,8).padding(.vertical,6).cockpit(21,color:s.activity.tint)
        }.frame(height:74)
    }
}
