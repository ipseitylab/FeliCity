import SwiftUI

extension StripKind {
  var color:Color {
    switch self {
    case .drive:return Color(red:0.25,green:0.30,blue:0.33)
    case .brtLane:return swatch(0x9a473b)
    case .brtPlatform:return swatch(0xa7a799)
    case .bus:return Color(red:0.64,green:0.265,blue:0.22)
    case .pierReserve:return Color(red:0.43,green:0.4,blue:0.29)
    case .nonMotor:return Color(red:0.09,green:0.42,blue:0.52)
    case .green:return Color(red:0.36,green:0.52,blue:0.22)
    case .sidewalk:return Color(red:0.52,green:0.51,blue:0.47)
    case .parking:return Color(red:0.28,green:0.40,blue:0.52)
    case .railTrack:return Color(red:0.46,green:0.36,blue:0.29)
    case .shoulder:return Color(red:0.37,green:0.37,blue:0.39)
    }
  }
}

struct SectionEditor:View {
  @ObservedObject var s:Studio
  @State private var index=0
  @State private var target:Int?
  @State private var saved=[Section]()
  private var parts:[Strip]{s.section.parts ?? []}
  private var focus:Int {max(0,min(index,parts.count-1))}
  private var storage:String {"city.felicity.sections.2"}
  private func t(_ k:String)->String{s.text(k)}
  private func persist(){
    if !s.isValidation,let data=try? JSONEncoder().encode(saved){UserDefaults.standard.set(data,forKey:storage)}
  }
  private func insert(_ kind:StripKind) {
    let n=parts.count
    _=s.section.dropStrip("felicity-strip/add/"+kind.rawValue,before:focus+1)
    if parts.count>n {index=focus+1}else{s.toast("blocked")}
  }
  private func button(_ symbol:String,_ label:String,_ action:@escaping ()->Void)->some View {
    Button(action:action){
      Image(systemName:symbol).font(.system(size:13,weight:.medium)).frame(width:33,height:29)
        .background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:7))
    }.buttonStyle(.plain).help(t(label)).accessibilityLabel(t(label))
  }
  private var cross:some View {
    ScrollView(.horizontal,showsIndicators:true){
      HStack(alignment:.bottom,spacing:2){
        ForEach(parts.indices,id:\.self){i in
          let p=parts[i]
          let width=max(26,CGFloat(p.width)*11)
          Button{index=i}label:{
            VStack(spacing:4){
              Image(systemName:p.kind.icon).font(.system(size:11,weight:.semibold)).foregroundStyle(focus==i ? accent:dim)
              ZStack{
                Rectangle().fill(p.swatchColor)
                if p.kind == .pierReserve {Image(systemName:"rectangle.portrait.fill").font(.system(size:22)).foregroundStyle(.white.opacity(0.65))}
                if p.kind.active {Image(systemName:p.direction<0 ? "arrow.down":"arrow.up").font(.system(size:13,weight:.bold))}
              }
              .frame(height:44).overlay(Rectangle().stroke(focus==i ? accent:Color.clear,lineWidth:2))
              Text(String(format:"%.1f",p.width)).font(.system(size:10,design:.monospaced))
            }.frame(width:width).contentShape(Rectangle())
          }.buttonStyle(.plain).help(t(p.kind.rawValue))
            .draggable("felicity-strip/move/\(i)")
            .dropDestination(for:String.self){values,point in
              target=nil
              let gap=point.x<width*0.5 ? i:i+1
              guard values.count==1,let next=s.section.dropStrip(values[0],before:gap) else{s.toast("blocked");return false}
              index=next;return true
            }isTargeted:{over in if over {target=i}else if target==i {target=nil}}
            .overlay(RoundedRectangle(cornerRadius:4).stroke(target==i ? Color.white:.clear,lineWidth:2).allowsHitTesting(false))
        }
      }.padding(2)
    }.frame(height:94)
  }
  @ViewBuilder private var edit:some View {
    if let p=parts[safe:focus] {
      let i=focus
      HStack{
        Text("\(i+1) · "+t(p.kind.rawValue)).fontWeight(.semibold)
        Spacer()
        button("chevron.left","moveLeft"){s.section.reorder(i,by:-1);index=i-1}.disabled(i==0)
        button("chevron.right","moveRight"){s.section.reorder(i,by:1);index=i+1}.disabled(i+1>=parts.count)
        button("plus.square.on.square","duplicate"){
          let ordinal=parts.prefix(i).filter{$0.kind.active}.count
          let rule=p.kind.active ? s.section.laneControl?[ordinal]:nil
          insert(p.kind)
          if parts.count>i+1,index==i+1, s.section.half*2-parts[i+1].width+p.width<=96 {
            s.section.parts?[i+1]=p
            if let rule {s.section.configure(ordinal+1,rule)}
          }
        }
        button("trash","erase"){
          if parts.count>1 && (!p.kind.active || s.section.count>1) {s.section.remove(i);index=max(0,i-1)}else{s.toast("laneKeepOne")}
        }
      }
      SurfacePaintPicker(strip:Binding(get:{s.section.parts?[safe:i] ?? p},set:{value in
        if parts.indices.contains(i) {s.section.parts?[i]=value}
      }),label:t("lanePaint"),reset:t("laneDefault"))
      HStack{
        Text(t("width")).foregroundStyle(dim)
        StepSlider(value:Binding(get:{s.section.parts?[safe:i]?.width ?? p.width},set:{v in
          if parts.indices.contains(i) && s.section.half*2-parts[i].width+v<=96 {s.section.parts?[i].width=v}
        }),bounds:p.kind.minWidth...9,step:0.1)
        Text(String(format:"%.1f m",p.width)).monospacedDigit().frame(width:49)
        if p.kind.active {button("arrow.up.arrow.down","swap"){s.section.parts?[i].direction *= -1}}
      }
    }
  }
  private var controls:some View {
    VStack(alignment:.leading,spacing:11){
      Text(t("laneDrag")).font(.system(size:11,weight:.semibold,design:.rounded)).foregroundStyle(dim)
      cross
      edit
      if s.section.hasBRT && ![1,-1].contains(where:{s.section.brtBerth($0) != nil}) {
        Text(t("laneNoBoard")).instrument(11.5).foregroundStyle(StudioPalette.amber)
      }
      if parts[safe:focus]?.kind == .pierReserve {
        Text(t("pierPurpose")).font(.system(size:11.5)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
      }
      if let p=parts[safe:focus],p.kind.active {
        let k=parts.prefix(focus).filter{$0.kind.active}.count
        LaneInspector(s:s,section:s.section,index:k){policy in s.section.configure(k,policy)}
      }
      Divider()
      Text(t("addStrip")).font(.system(size:11,weight:.semibold)).foregroundStyle(dim)
      LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:4),spacing:5){
        ForEach(s.section.palette,id:\.self){kind in
          Button{insert(kind)}label:{
            VStack(spacing:5){
              Image(systemName:kind.icon).foregroundStyle(.white)
              Text(t(kind.rawValue)).font(.system(size:10.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:44).background(kind.color.opacity(0.82),in:RoundedRectangle(cornerRadius:7))
          }.buttonStyle(.plain).draggable("felicity-strip/add/"+kind.rawValue)
        }
      }
      if !saved.isEmpty {
        HStack{
          Menu(t("preset")){
            ForEach(saved.indices,id:\.self){i in
              Button("#\(i+1)   "+(saved[i].parts ?? []).map{t($0.kind.rawValue)}.joined(separator:" · ")){s.section=saved[i];index=0}
            }
          }.menuStyle(.borderlessButton)
          Menu{
            ForEach(saved.indices,id:\.self){i in Button("#\(i+1)"){saved.remove(at:i);persist()}}
          }label:{Image(systemName:"trash")}.menuStyle(.borderlessButton).fixedSize().help(t("deletePreset"))
        }
      }
      HStack{
        Button(t("restorePreset")){s.section=Section.preset(s.section.kind);s.builder=false}
        Spacer()
        Button(t("savePreset")){if !saved.contains(s.section){saved.append(s.section);persist()}}.disabled(saved.count>=24)
        Button(t("apply")){s.builder=false}.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(ink)
      }.controlSize(.small)
    }.padding(.horizontal,16).padding(.bottom,16).padding(.top,11)
  }
  var body:some View {
    VStack(spacing:0){
      HStack{Image(systemName:"slider.horizontal.3").foregroundStyle(accent)
        Text(t("custom")).font(.system(size:14,weight:.semibold));Spacer()
        Text(String(format:"%.1f m",s.section.half*2)).monospacedDigit().foregroundStyle(accent)
        button("xmark","close"){s.builder=false}
      }.padding(.horizontal,16).padding(.top,16).fixedSize(horizontal:false,vertical:true)
      PanelScroll(tint:accent) {controls}
    }.frame(width:365)
      .cockpit(17,color:accent)
      .frame(maxHeight:712,alignment:.top)
      .onAppear{
        index=parts.firstIndex{$0.kind.active} ?? 0
        if !s.isValidation,let data=UserDefaults.standard.data(forKey:storage),let list=try? JSONDecoder().decode([Section].self,from:data){
          saved=Array(list.filter{$0.valid && $0.custom && (1...8).contains($0.lanes)}.prefix(24))
        }
      }
  }
}
private extension Array {
  subscript(safe index:Int)->Element?{indices.contains(index) ? self[index]:nil}
}
