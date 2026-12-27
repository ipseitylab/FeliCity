import SwiftUI
import AppKit

/// Fresh work sites start paused. Show one action, using the current key
/// binding, so a newcomer can make a first edit without reading a manual.
struct WorkshopGrid:View {
    @ObservedObject var s:Studio
    private static let covers:[PlayableCity:NSImage]={
        var photos=[PlayableCity:NSImage]()
        for city in PlayableCity.workshops {
            if let stem=city.workshopFile,
               let url=Bundle.module.url(forResource:stem,withExtension:"png",subdirectory:"Resources/Practice") {
                photos[city]=NSImage(contentsOf:url)
            }
        }
        return photos
    }()
    private func action(_ city:PlayableCity)->GameKey {
        switch city {
        case .junction:.hub
        case .turbine:.playPause
        case .busway,.skyBRT:.traffic
        case .courts:.zone
        case .street:.firstPerson
        case .hubAirport:.campus
        case .diamond:.road
        default:.survey
        }
    }

    var body:some View {
        ScrollView {
            LazyVGrid(columns:[.init(.flexible()),.init(.flexible())],spacing:10) {
                ForEach(PlayableCity.workshops,id:\.self){city in
                    Button {s.pickExample(city)} label:{
                        HStack(spacing:12) {
                            ZStack {
                                if let image=Self.covers[city] {
                                    Image(nsImage:image).resizable().scaledToFill()
                                } else {
                                    Image(systemName:"map").font(.title)
                                }
                            }
                            .frame(width:122,height:95)
                            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                            .accessibilityHidden(true)
                            VStack(alignment:.leading,spacing:5){
                                Text(s.text(city.title)).font(.system(size:15,weight:.semibold))
                                    .lineLimit(2).minimumScaleFactor(0.88)
                                Text(s.text("practiceTask"+city.rawValue))
                                    .font(.system(size:12.5)).foregroundStyle(.secondary).lineLimit(2)
                                if let input=s.bindings[action(city)] {
                                    HStack(spacing:6){
                                        Text(input.label).padding(.horizontal,5).frame(minWidth:18,minHeight:17)
                                            .background(accent.opacity(0.16),in:RoundedRectangle(cornerRadius:4))
                                        Text(s.text(action(city).title))
                                    }.font(.system(size:11,weight:.medium)).lineLimit(1)
                                        .foregroundStyle(accent).minimumScaleFactor(0.78)
                                }
                            }.multilineTextAlignment(.leading)
                            Spacer(minLength:0)
                        }.padding(.leading,6).padding(.trailing,4).frame(height:107)
                    }.buttonStyle(TouchPoint(radius:17))
                }
            }
        }
    }
}
