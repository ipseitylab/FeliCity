import SwiftUI

/// Stage choice changes the map, deficit finder and actual household count
/// together. The university total is citywide and has no distance ring.
struct SchoolKey:View {
    @ObservedObject var s:Studio
    let layer:ServiceLayer
    private func t(_ k:String)->String {s.text(k)}
    private func row(_ name:String,_ value:String,_ color:Color = .primary)->some View {
        HStack(spacing:4) {
            Text(t(name)).foregroundStyle(dim)
            Spacer(minLength:1)
            Text(value).monospacedDigit().foregroundStyle(color)
        }.instrument(11.5).lineLimit(1).minimumScaleFactor(0.79)
    }
    private func stageButton(_ mode:ServiceLayer)->some View {
        Button {s.pickInformation(mode)}label:{
            Text(t(mode.stage?.title ?? "school"))
                .font(.system(size:11.3,weight:.semibold,design:.rounded))
                .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                .padding(.vertical,2).frame(maxWidth:.infinity,minHeight:27,maxHeight:.infinity)
        }.buttonStyle(TouchPoint(on:layer==mode,hue:accent))
    }
    var body:some View {
        let census=s.city.town.schoolReport ?? SchoolCensus()
        VStack(alignment:.leading,spacing:4) {
            if let stage=layer.stage {
                HStack(spacing:4){
                    ForEach(ServiceLayer.classes,id:\.self) {stageButton($0)}
                }.fixedSize(horizontal:false,vertical:true)
                let i=stage.rawValue
                row("admittedPupils","\(census.admitted[i].formatted()) / \(census.eligible[i].formatted())")
                row("enrolmentSpaces","\(census.enrolled[i].formatted()) / \(census.seats[i].formatted())")
                row("studiesAcrossCity","\(census.university.formatted()) / \(census.universitySeats.formatted())")
                let deficit=max(0,census.eligible[i]-census.admitted[i])
                row("localShortfall",deficit.formatted(),deficit>0 ? StudioPalette.amber:accent)
            } else {
                row("adultsWithSchool","\(census.attained.formatted()) / \(census.adults.formatted())")
                let levels=census.levels
                let colors=[0xe56b68,0xe89544,0xe4b456,0x83ca8a,0x33cba9]
                let labels=["noDiploma","fundamentals","highSchool","associate","degreeHolder"]
                Grid(alignment:.leading,horizontalSpacing:6,verticalSpacing:4) {
                    ForEach(labels.indices,id:\.self) {i in
                        GridRow {
                            Text(t(labels[i])).foregroundStyle(dim)
                                .fixedSize(horizontal:false,vertical:true).layoutPriority(1)
                            GeometryReader{g in
                                let part=CGFloat(levels[i])/CGFloat(max(1,census.adults))
                                Capsule().fill(.white.opacity(0.085)).overlay(alignment:.leading){
                                    Capsule().fill(swatch(colors[i])).frame(width:g.size.width*part)
                                }
                            }.frame(minWidth:48,maxWidth:.infinity).frame(height:5)
                            Text(levels[i].formatted()).monospacedDigit().fixedSize()
                                .gridColumnAlignment(.trailing)
                        }
                    }
                }.font(.system(size:11.3,weight:.semibold,design:.rounded))
            }
            Text(t(layer.stage == nil ? "qualificationHint":"schoolKeyHint"))
                .font(.system(size:10.9,weight:.semibold,design:.rounded))
                .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
}
