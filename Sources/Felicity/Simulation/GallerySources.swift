import SwiftUI

struct GallerySources:View {
    @ObservedObject var s:Studio
    let band:UtilityBand
    var body:some View{
        let hud=HUD(s:s)
        VStack(alignment:.leading,spacing:7){
            Label(s.text("mainsAuto"),systemImage:"checkmark.circle.fill").instrument(12,weight:.semibold).foregroundStyle(accent)
            Text(s.text("plantPlacementHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(band.sourceKinds,id:\.self){kind in
                    Button{
                        s.chooseCivic(.site);s.chooseAsset(BuildingAsset(kind,.district))
                    }label:{
                        Label(hud.t(kind.rawValue),systemImage:"plus.circle.fill").instrument(11.5,weight:.semibold)
                            .lineLimit(2).minimumScaleFactor(0.76).frame(maxWidth:.infinity,minHeight:36)
                    }.buttonStyle(TouchPoint(on:false))
                }
            }
        }.padding(10).recess(12)
    }
}
