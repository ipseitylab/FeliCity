import SwiftUI
import AppKit

/// Compact descriptors are built only when the player opens the shelf.
/// Photographs are requested by the visible LazyVGrid rows, never up front.
struct GameOption {
    var name:String
    var symbol:String
    var detail:String
    var art:String?
    var group:String
    var hue:Color
    var badge:String
    var search:String
    var enabled:Bool
    var road:Section?
    var bridge:WaterStructure?
    var transfer:CrossDesign?
    init(_ name:String,_ symbol:String,_ detail:String="",art:String?=nil,
         group:String="",hue:Color=accent,badge:String="",search:String="",enabled:Bool=true,road:Section?=nil,bridge:WaterStructure?=nil,transfer:CrossDesign?=nil) {
        self.name=name;self.symbol=symbol;self.detail=detail;self.art=art;self.group=group
        self.hue=hue;self.badge=badge;self.search=search;self.enabled=enabled;self.road=road;self.bridge=bridge;self.transfer=transfer
    }
    var spoken:String {[name,detail,badge].filter{!$0.isEmpty}.joined(separator:" · ")}
    func matches(_ tokens:[String])->Bool {
        guard !tokens.isEmpty else{return true}
        let content=[name,detail,badge,group,search].joined(separator:" ")
        return tokens.allSatisfy{content.localizedStandardContains($0)}
    }
    @MainActor @ViewBuilder func portrait(compact:Bool,selected:Bool)->some View {
        if let transfer {
            ZStack{
                LightTable(tint:hue,selected:selected)
                TransferPortrait(transfer:transfer)
            }.clipShape(RoundedRectangle(cornerRadius:compact ? 8:11))
        }else if let bridge {
            ZStack{
                LightTable(tint:hue,selected:selected)
                BridgePortrait(bridge:bridge)
            }.clipShape(RoundedRectangle(cornerRadius:compact ? 8:11))
        }else if let road {
            ZStack {
                LightTable(tint:hue,selected:selected)
                RoadPortrait(section:road).equatable().padding(1)
            }.clipShape(RoundedRectangle(cornerRadius:compact ? 8:11))
        }else if let art {
            ZStack {
                LightTable(tint:hue,selected:selected)
                ModelArt(art,small:compact,symbol:symbol).equatable().padding(compact ? 1:4)
            }.clipShape(RoundedRectangle(cornerRadius:compact ? 8:11))
        }else{
            ZStack {
                RoundedRectangle(cornerRadius:compact ? 9:12)
                    .fill(LinearGradient(colors:[hue.opacity(0.23),hue.opacity(0.08)],startPoint:.topLeading,endPoint:.bottomTrailing))
                Image(systemName:symbol).font(.system(size:compact ? 17:27,weight:.medium))
                    .symbolRenderingMode(.hierarchical).foregroundStyle(hue)
            }
        }
    }
}

@MainActor final class ChoiceBook:ObservableObject,Identifiable {
    let id=UUID()
    let title:String,hint:String
    let choices:[GameOption]
    let selected:Int?
    let groups:[String]
    let columns:Int
    @Published var query="" {didSet{if oldValue != query {filter()}}}
    @Published var group="" {didSet{if oldValue != group {filter()}}}
    @Published private(set) var visible=[Int]()
    @Published private(set) var cursor:Int?
    private var commit:((Int)->Void)?
    init(_ title:String,hint:String="",items:[GameOption],current:Int?,choose:@escaping(Int)->Void) {
        self.title=title;self.hint=hint;choices=items;selected=current;commit=choose
        var seen=Set<String>()
        groups=items.map(\.group).filter{!$0.isEmpty && seen.insert($0).inserted}
        columns=items.count<=3 ? max(1,items.count):items.count<=6 ? 3:4
        filter()
    }
    private func filter(){
        let words=query.split(whereSeparator:\.isWhitespace).map(String.init)
        visible=choices.indices.filter{i in
            let item=choices[i]
            return (group.isEmpty || item.group==group) && item.matches(words)
        }
        cursor=selected.flatMap{visible.contains($0) ? $0:nil} ?? visible.first
    }
    func move(_ step:Int) {
        guard !visible.isEmpty else{return}
        let current=cursor.flatMap{visible.firstIndex(of:$0)} ?? 0
        cursor=visible[clamp(current+step,0,visible.count-1)]
    }
    func select(_ i:Int) {
        guard choices.indices.contains(i),choices[i].enabled,visible.contains(i) else{return}
        let action=commit;commit=nil;action?(i)
    }
    func close(){commit=nil}
}

extension Studio {
    func presentOptions<T:Hashable>(_ title:String,hint:String="",_ source:Binding<T>,_ values:[T],_ item:(T)->GameOption) {
        guard !values.isEmpty else{return}
        let selected=values.firstIndex(of:source.wrappedValue)
        let cards=values.map(item)
        optionBook=ChoiceBook(title,hint:hint,items:cards,current:selected){[weak self] i in
            guard let self,values.indices.contains(i) else{return}
            self.closeOptions()
            if source.wrappedValue != values[i] {source.wrappedValue=values[i]}
        }
    }
    func closeOptions(){
        optionBook?.close();optionBook=nil
        if let window=NSApp?.keyWindow as? GameWindow,window.game===self,let surface=window.surface {
            window.makeFirstResponder(surface)
        }
    }
}

/// Replaces long native menus while using the original typed binding.
/// The current value is visible even if an associated site was removed.
struct ChoiceField<T:Hashable>:View {
    let s:Studio
    let title:String,hint:String
    var selection:Binding<T>
    let values:()->[T]
    let card:(T)->GameOption
    var compact=false
    init(_ s:Studio,_ title:String,hint:String="",selection:Binding<T>,compact:Bool=false,
         choices:@autoclosure @escaping ()->[T],card:@escaping(T)->GameOption) {
        self.s=s;self.title=title;self.hint=hint;self.selection=selection
        self.card=card;values=choices;self.compact=compact
    }
    func open(){s.presentOptions(title,hint:hint,selection,values(),card)}
    var body:some View {
        let current=card(selection.wrappedValue)
        Button(action:open) {
            HStack(spacing:9) {
                current.portrait(compact:true,selected:true)
                    .frame(width:current.art==nil && current.bridge==nil && current.road==nil && current.transfer==nil ? 36:60,height:36)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:2.5) {
                    if !title.isEmpty {Text(title).instrument(10.8,weight:.medium).foregroundStyle(dim)}
                    Text(current.name).font(.system(size:12.5,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.84)
                }.frame(maxWidth:.infinity,alignment:.leading)
                if !compact && !current.badge.isEmpty {
                    Text(current.badge).instrument(11).foregroundStyle(current.hue).fixedSize()
                }
                Image(systemName:"square.grid.2x2").font(.system(size:13,weight:.medium))
                    .foregroundStyle(dim).padding(.trailing,5)
            }.padding(6).contentShape(Rectangle())
        }.buttonStyle(TouchPoint(hue:current.hue,radius:12,quiet:false))
            .accessibilityLabel(title).accessibilityValue(current.spoken)
            .help(hint.isEmpty ? s.text("browseChoices"):hint)
    }
}

struct ChoiceBrowser:View {
    let s:Studio
    @ObservedObject var book:ChoiceBook
    let size:CGSize
    private var tint:Color {s.activity.tint}
    private func t(_ key:String)->String{s.text(key)}
    @ViewBuilder private func tile(_ i:Int)->some View {
        let item=book.choices[i],selected=book.selected==i
        let cursor=book.cursor==i
        Button{book.select(i)}label:{
            VStack(alignment:.leading,spacing:7) {
                ZStack(alignment:.topTrailing) {
                    item.portrait(compact:false,selected:selected).frame(maxWidth:.infinity).frame(height:87)
                    if selected {
                        Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(ink,item.hue).font(.system(size:19,weight:.bold))
                            .shadow(radius:2).padding(6)
                    }
                    if !item.badge.isEmpty {
                        Text(item.badge).instrument(10.8,weight:.bold)
                            .padding(.horizontal,6).padding(.vertical,3).background(ink.opacity(0.84),in:Capsule())
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading).padding(6)
                    }
                }.frame(height:87)
                Text(item.name).font(.system(size:13.5,weight:.bold)).lineLimit(2).minimumScaleFactor(0.84)
                    .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(selected ? item.hue:.white)
                if !item.detail.isEmpty {
                    Text(item.detail).font(.system(size:11.8,weight:.medium)).lineLimit(3).minimumScaleFactor(0.9)
                        .fixedSize(horizontal:false,vertical:true).foregroundStyle(dim)
                }
                Spacer(minLength:0)
            }.padding(9).frame(maxWidth:.infinity,minHeight:143,alignment:.topLeading)
                .recess(15,selected:selected,color:item.hue)
                .overlay{if cursor && !selected {RoundedRectangle(cornerRadius:15).strokeBorder(tint.opacity(0.8),lineWidth:1.2)}}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!item.enabled)
            .accessibilityLabel(item.spoken).accessibilityAddTraits(selected ? .isSelected:[])
            .help(item.spoken)
    }
    private var header:some View{
        HStack(spacing:12){
            Image(systemName:"square.grid.2x2.fill").font(.system(size:17)).foregroundStyle(tint)
            VStack(alignment:.leading,spacing:4) {
                Text(book.title).instrument(18,weight:.bold)
                if !book.hint.isEmpty {
                    Text(book.hint).font(.system(size:12,weight:.medium)).lineLimit(3)
                        .fixedSize(horizontal:false,vertical:true).foregroundStyle(dim)
                }
            }
            Spacer()
            if book.choices.count>6 {
                HStack(spacing:7){
                    Image(systemName:"magnifyingglass").foregroundStyle(dim)
                    TextField(t("choiceSearch"),text:$book.query).textFieldStyle(.plain).onSubmit{
                        if let i=book.cursor {book.select(i)}
                    }
                    if !book.query.isEmpty {
                        Button{book.query=""}label:{Image(systemName:"xmark.circle.fill")}
                            .buttonStyle(.plain).accessibilityLabel(t("choiceClear"))
                    }
                }.padding(10).frame(width:190).recess(10)
            }
            BadgeButton(symbol:"xmark",title:t("close"),extent:32){s.closeOptions()}
        }
    }
    private func tabs(_ names:ArraySlice<String>)->some View {
        ForEach(names,id:\.self){name in
            Button{book.group=name}label:{
                Text(name.isEmpty ? t("choiceAll"):name)
                    .font(.system(size:12,weight:.semibold,design:.rounded))
                    .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center)
                    .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:30)
            }.buttonStyle(TouchPoint(on:book.group==name,hue:tint,radius:9))
        }
    }
    private var filters:some View {
        let names=[""]+book.groups
        let split=(names.count+1)/2
        return ViewThatFits(in:.horizontal) {
            HStack(spacing:6){tabs(names[...])}.fixedSize()
            Grid(horizontalSpacing:6,verticalSpacing:6) {
                GridRow {tabs(names.prefix(split))}
                GridRow {tabs(names.dropFirst(split))}
            }
            ScrollView(.horizontal) {
                HStack(spacing:6){tabs(names[...])}
            }.frame(height:32)
        }
    }
    var body:some View {
        let columns=book.columns
        let rows=(book.choices.count+columns-1)/columns
        let height=min(CGFloat(rows)*198+4,max(197,size.height-(book.groups.count>1 ? 268:222)))
        ZStack{
            Color.black.opacity(0.37).contentShape(Rectangle()).onTapGesture{s.closeOptions()}
            VStack(alignment:.leading,spacing:15) {
                header
                if book.groups.count>1 {filters}
                Divider()
                ScrollViewReader{scroll in
                    ScrollView {
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:11,alignment:.top),count:columns),spacing:11){
                            ForEach(book.visible,id:\.self){i in tile(i).id(i)}
                        }.padding(2)
                    }
                    .overlay{
                        if book.visible.isEmpty {
                            VStack(spacing:14) {
                                Image(systemName:"magnifyingglass").font(.title)
                                Text(t("choiceNoMatches")).foregroundStyle(dim)
                                Button(t("choiceClear")){book.group="";book.query=""}
                            }
                        }
                    }
                    .onChange(of:book.cursor,initial:true){old,new in
                        guard let new else{return}
                        if old==new,let index=book.visible.firstIndex(of:new) {
                            // Open on a row boundary with the selection in context.
                            let start=max(0,index/columns-1)*columns
                            scroll.scrollTo(book.visible[start],anchor:.top)
                        }else{scroll.scrollTo(new)}
                    }
                }.frame(maxHeight:height)
                HStack(spacing:10) {
                    Text("\(book.visible.count) / \(book.choices.count)").instrument(12).foregroundStyle(dim)
                    if let i=book.selected {
                        Image(systemName:"checkmark.circle.fill").foregroundStyle(book.choices[i].hue)
                        Text(book.choices[i].name).instrument(12)
                    }
                    Spacer()
                    Text(t("choiceKeys")).instrument(11.5,weight:.medium).foregroundStyle(dim)
                }
            }.padding(21).frame(width:min(size.width-76,CGFloat(max(3,columns))*213+38))
                .cockpit(23,color:tint)
                .frame(maxHeight:size.height-46)
        }
    }
}
