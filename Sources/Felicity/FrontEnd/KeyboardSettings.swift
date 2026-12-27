import SwiftUI

struct KeyboardSettings:View {
    @ObservedObject var s:Studio
    @State private var group:KeyGroup = .navigation
    @State private var advanced=false
    private func t(_ key:String)->String {s.text(key)}

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Picker(t("keySettings"),selection:$group) {
                ForEach(KeyGroup.allCases,id:\.self){section in
                    Text(t("keys"+section.rawValue)).tag(section)
                }
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of:group){_,_ in s.listen(for:nil)}
            if group == .navigation {
                DisclosureGroup(isExpanded:$advanced) {
                    CameraPreferences(s:s).padding(.top,8)
                }label:{
                    Label(t("keyCameraTune"),systemImage:"slider.horizontal.3").font(.callout)
                }
            }
            Text(t("keyHint")).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
            VStack(alignment:.leading,spacing:6) {
                ForEach(group.keys,id:\.self) {key in
                    let on=s.listeningKey==key
                    HStack(spacing:10) {
                        Text(t(key.title)).font(.system(size:14,weight:on ? .semibold:.regular))
                        Spacer(minLength:4)
                        if on {
                            Button(t("cancel")){s.listen(for:nil)}.buttonStyle(.plain)
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Button {s.listen(for:on ? nil:key)} label:{
                            Text(on ? t("keyPress"):s.bindings.label(key))
                                .font(.system(size:13.5,weight:.semibold,design:.rounded))
                                .lineLimit(1).minimumScaleFactor(0.78)
                                .frame(width:111,height:31)
                        }.buttonStyle(TouchPoint(on:on,hue:accent,radius:9))
                            .accessibilityLabel(t(key.title)).accessibilityValue(s.bindings.label(key))
                        Button{s.propose(nil,for:key)} label:{Image(systemName:"xmark.circle")}
                            .buttonStyle(.plain).disabled(s.bindings[key]==nil)
                            .accessibilityLabel(t("keyUnbind")).help(t("keyUnbind"))
                        Button{s.propose(key.defaultBinding,for:key)} label:{Image(systemName:"arrow.counterclockwise")}
                            .buttonStyle(.plain).disabled(s.bindings[key]==key.defaultBinding)
                            .accessibilityLabel(t("keyRestore")).help(t("keyRestore"))
                    }.padding(.vertical,3)
                    if on,let conflict=s.keyConflict,let other=s.bindings.owner(conflict) {
                        HStack {
                            Image(systemName:"arrow.left.arrow.right")
                            Text(conflict.label+" · "+t("keyInUse")+" "+t(other.title))
                                .fixedSize(horizontal:false,vertical:true)
                            Spacer()
                            Button(t("keySwap")) {s.swapShortcuts()}
                        }.font(.callout).foregroundStyle(StudioPalette.amber)
                            .padding(10).background(.orange.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
                    }else if on && s.reservedWarning {
                        Text(t("keyReserved")).font(.callout).foregroundStyle(StudioPalette.amber)
                    }
                    if key != group.keys.last {Divider()}
                }
            }.padding(14).background(.black.opacity(0.14),in:RoundedRectangle(cornerRadius:16))
        }
    }
}

struct ShortcutHelp:View {
    @ObservedObject var s:Studio
    private func t(_ key:String)->String {s.text(key)}
    private func row(_ name:String,_ keys:String)->some View {
        HStack {
            Text(t(name))
            Spacer()
            Text(keys).font(.system(size:13,weight:.medium,design:.rounded))
                .padding(.horizontal,10).padding(.vertical,5)
                .background(.white.opacity(0.1),in:RoundedRectangle(cornerRadius:7))
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                Text(t("menuGuide")).fixedSize(horizontal:false,vertical:true).lineSpacing(4).opacity(0.87)
                Button {s.settingsTab=3;s.presentMenu(.settings)}label:{
                    Label(t("keySettings"),systemImage:"keyboard")
                }.controlSize(.large)
                CameraLegend(s:s)
                ForEach(KeyGroup.allCases,id:\.self){group in
                    Text(t("keys"+group.rawValue)).font(.headline).foregroundStyle(accent).padding(.top,9)
                    ForEach(group.keys,id:\.self){key in
                        if s.bindings[key] != nil {row(key.title,s.bindings.label(key))}
                    }
                }
                Divider()
                row("menuBack","Esc")
                row("cityDesk","⌘ K")
                row("menuFiles","⌘ S   /   ⌘ O")
                row("menuSettings","⌘ ,")
                row("screen","⌃ ⌘ F")
                row("undo","⌘ Z")
                row("redo","⇧ ⌘ Z")
            }
        }
    }
}

struct WalkStrip:View {
    @ObservedObject var s:Studio
    private var walk:Bool {s.cameraMode == .walk}
    private func keys(_ list:[GameKey])->String {list.map{s.bindings.label($0)}.joined(separator:" ")}
    var body:some View {
        VStack {
            Spacer()
            HStack(spacing:15) {
                Label(s.text(walk ? "keyFirstPerson":"keyFreeFly"),systemImage:walk ? "figure.walk":"airplane")
                    .foregroundStyle(accent)
                Divider().frame(height:16)
                Text(keys([.moveForward,.moveLeft,.moveBack,.moveRight])+"  "+s.text("menuMove"))
                Text(keys([.turnLeft,.lookUp,.lookDown,.turnRight])+"  "+s.text("keyLook"))
                if !walk {Text(keys([.descend,.ascend])+"  "+s.text("camHeight"))}
                Text(keys([.zoomOut,.zoomIn])+"  "+s.text("camZoom"))
                Button {s.settingsTab=3;s.presentMenu(.settings)}label:{
                    Image(systemName:"keyboard").frame(width:32,height:26)
                }.buttonStyle(.plain).help(s.text("keySettings")).accessibilityLabel(s.text("keySettings"))
                Button{s.restoreAerial()}label:{
                    Text(s.text("keyLeave")+"  Esc").padding(.horizontal,10).frame(height:30)
                }.buttonStyle(TouchPoint(radius:9))
            }.instrument(13,weight:.medium).padding(.vertical,9).padding(.horizontal,15).hud(18)
        }.padding(.bottom,20)
    }
}

