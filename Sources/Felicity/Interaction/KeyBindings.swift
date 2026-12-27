import AppKit

/// Use physical positions for gameplay, retaining letter/numeric keycaps
/// when the player switches to a Chinese input method. AppKit still owns
/// menu equivalents, text input and system shortcuts.
struct KeyStroke:Equatable,Hashable,Codable,Sendable {
    let code:UInt16
    let shifted:Bool
    init(_ code:UInt16,shift:Bool=false) {self.code=code;shifted=shift}
    static let labels:[UInt16:String]=[
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",10:"§",
        11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",
        21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",
        31:"O",32:"U",33:"[",34:"I",35:"P",36:"↩",37:"L",38:"J",39:"'",40:"K",
        41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"⇥",49:"Space",
        50:"\u{60}",51:"⌫",65:"Num .",67:"Num ×",69:"Num +",71:"Clear",75:"Num /",76:"⌤",
        78:"Num −",81:"Num =",82:"Num 0",83:"Num 1",84:"Num 2",85:"Num 3",86:"Num 4",
        87:"Num 5",88:"Num 6",89:"Num 7",91:"Num 8",92:"Num 9",
        96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",103:"F11",105:"F13",
        106:"F16",107:"F14",109:"F10",111:"F12",113:"F15",114:"Help",115:"Home",
        116:"Page Up",117:"⌦",118:"F4",119:"End",120:"F2",121:"Page Down",122:"F1",
        123:"←",124:"→",125:"↓",126:"↑"
    ]
    var supported:Bool {Self.labels[code] != nil}
    var label:String {(shifted ? "⇧ ":"")+(Self.labels[code] ?? "—")}
    @MainActor static func input(_ event:NSEvent)->Self? {
        guard event.modifierFlags.intersection([.control,.option,.command]).isEmpty else{return nil}
        let value=Self(event.keyCode,shift:event.modifierFlags.contains(.shift))
        return value.supported ? value:nil
    }
}

enum KeyGroup:String,CaseIterable,Sendable {
    case navigation,simulation,construction,tools
    var keys:[GameKey] {
        switch self {
        case .navigation:[.firstPerson,.freeFly,.moveForward,.moveBack,.moveLeft,.moveRight,.ascend,.descend,
                          .lookUp,.lookDown,.turnLeft,.turnRight,.zoomIn,.zoomOut,.northUp,.overhead,.levelView,
                          .stepLeft,.stepRight,.focusPointer,.resetZoom,.returnView]
        case .simulation:[.playPause,.slower,.faster,.atlas,.panel,.infoLayers,.viewPin,.takeShot]
        case .construction:[.finish,.stepBack,.rotate,.higher,.lower,.groundLevel,.undo,.redo]
        case .tools:[.road,.terrain,.camera,.survey,.city,.manage,.workshop,.traffic,.transport,.zone,.council,.hub,.campus]
        }
    }
}
enum GameKey:String,CaseIterable,Codable,Sendable {
    case moveForward,moveBack,moveLeft,moveRight,ascend,descend
    case lookUp,lookDown,turnLeft,turnRight,zoomIn,zoomOut,firstPerson,freeFly,northUp,returnView
    case overhead,levelView,stepLeft,stepRight,focusPointer,resetZoom
    case playPause,slower,faster,atlas,panel,infoLayers,viewPin,takeShot
    case finish,stepBack,rotate,higher,lower,groundLevel,undo,redo
    case road,terrain,camera,survey,city,manage,workshop,traffic,transport,zone,council,hub,campus

    var title:String {"key"+rawValue}
    var defaultBinding:KeyStroke? {
        switch self {
        case .moveForward:KeyStroke(13)
        case .moveBack:KeyStroke(1)
        case .moveLeft:KeyStroke(0)
        case .moveRight:KeyStroke(2)
        case .ascend:KeyStroke(14)
        case .descend:KeyStroke(12)
        case .lookUp:KeyStroke(126)
        case .lookDown:KeyStroke(125)
        case .turnLeft:KeyStroke(123)
        case .turnRight:KeyStroke(124)
        case .zoomIn:KeyStroke(24)
        case .zoomOut:KeyStroke(27)
        case .firstPerson:KeyStroke(3)
        case .freeFly:KeyStroke(5)
        case .northUp:KeyStroke(45)
        case .overhead:KeyStroke(7)
        case .levelView:KeyStroke(9)
        case .stepLeft:KeyStroke(38)
        case .stepRight:KeyStroke(37)
        case .focusPointer:KeyStroke(16)
        case .resetZoom:KeyStroke(29)
        case .returnView:KeyStroke(115)
        case .playPause:KeyStroke(49)
        case .slower:KeyStroke(33)
        case .faster:KeyStroke(30)
        case .atlas:KeyStroke(46)
        case .panel:KeyStroke(48)
        case .infoLayers:KeyStroke(34)
        case .viewPin:KeyStroke(11,shift:true)
        case .takeShot:KeyStroke(35,shift:true)
        case .finish:KeyStroke(36)
        case .stepBack:KeyStroke(51)
        case .rotate:KeyStroke(15)
        case .higher:KeyStroke(116)
        case .lower:KeyStroke(121)
        case .groundLevel:KeyStroke(44)
        case .undo,.redo:nil
        case .road:KeyStroke(18)
        case .terrain:KeyStroke(19)
        case .camera:KeyStroke(20)
        case .survey:KeyStroke(21)
        case .city:KeyStroke(23)
        case .manage:KeyStroke(22)
        case .workshop:KeyStroke(26)
        case .traffic:KeyStroke(28)
        case .transport:KeyStroke(17)
        case .zone:KeyStroke(6)
        case .council:KeyStroke(8)
        case .hub:KeyStroke(4)
        case .campus:KeyStroke(35)
        }
    }
    /// Movement tokens are independent of keyboard layout and of the
    /// modifier state when the key is released.
    var holdToken:UInt16? {
        switch self {
        case .moveForward,.moveBack,.moveLeft,.moveRight,.ascend,.descend,
             .lookUp,.lookDown,.turnLeft,.turnRight,.zoomIn,.zoomOut:defaultBinding?.code
        default:nil
        }
    }
}

struct CameraTuning:Codable,Equatable,Sendable {
    var movement=100,rotation=100,zoom=100
    var flight=32
    var dampening=24
    var cursorZoom=true,reverseWheel=false
    var valid:Bool {
        (25...250).contains(movement) && (25...250).contains(rotation) && (25...250).contains(zoom) &&
        (5...160).contains(flight) && (0...80).contains(dampening)
    }
}

struct KeyBindings:Codable,Equatable,Sendable {
    private var custom=[String:KeyStroke]()
    private var unbound=Set<String>()
    var angularSpeed=72
    var walkSpeed=35 // decimetres / second
    var reversedLook=false
    // Optional so existing remappings load without a settings migration.
    private var tuning:CameraTuning?
    var camera:CameraTuning {
        get {tuning ?? CameraTuning()}
        set {tuning=newValue == CameraTuning() ? nil:newValue}
    }

    subscript(_ action:GameKey)->KeyStroke? {
        if unbound.contains(action.rawValue) {return nil}
        return custom[action.rawValue] ?? action.defaultBinding
    }
    func label(_ action:GameKey)->String {self[action]?.label ?? "—"}
    func owner(_ stroke:KeyStroke)->GameKey? {GameKey.allCases.first{self[$0]==stroke}}
    /// The two adjacent keys on a compact keyboard follow Page Up/Down
    /// only while the player uses the defaults. Shift also bypasses snapping.
    func roadAction(_ stroke:KeyStroke)->GameKey? {
        if let key=action(stroke) {return key}
        if let key=owner(KeyStroke(stroke.code)) {
            return key == .higher || key == .lower ? key:nil
        }
        if stroke.code==47,self[.higher]==GameKey.higher.defaultBinding {return .higher}
        if stroke.code==43,self[.lower]==GameKey.lower.defaultBinding {return .lower}
        return nil
    }
    func action(_ stroke:KeyStroke)->GameKey? {
        if let key=owner(stroke){return key}
        // Keypad equivalents follow the defaults until explicitly rebound.
        if stroke == KeyStroke(76),self[.finish]==KeyStroke(36) {return .finish}
        if stroke.code==69,self[.zoomIn]==KeyStroke(24),owner(KeyStroke(69))==nil {return .zoomIn}
        if stroke.code==78,self[.zoomOut]==KeyStroke(27),owner(KeyStroke(78))==nil {return .zoomOut}
        if stroke.shifted,let key=owner(KeyStroke(stroke.code)),key.holdToken != nil {return key}
        return nil
    }
    private mutating func put(_ value:KeyStroke?,on key:GameKey) {
        if let value {
            custom[key.rawValue]=key.defaultBinding==value ? nil:value
            unbound.remove(key.rawValue)
        }else{
            custom[key.rawValue]=nil
            if key.defaultBinding != nil {unbound.insert(key.rawValue)}
            else {unbound.remove(key.rawValue)}
        }
    }
    /// No other action loses a shortcut without an explicit swap.
    @discardableResult mutating func assign(_ stroke:KeyStroke?,to target:GameKey,swap:Bool=false)->Bool {
        if let stroke {
            guard stroke.supported else{return false}
            if let prior=owner(stroke),prior != target {
                guard swap else{return false}
                put(self[target],on:prior)
            }
        }
        put(stroke,on:target)
        return true
    }
    /// An added default must not invalidate the user's other assignments.
    mutating func preserveAssignments() {
        let occupied=Set(custom.values)
        for key in GameKey.allCases where custom[key.rawValue]==nil {
            if let value=key.defaultBinding,occupied.contains(value) {unbound.insert(key.rawValue)}
        }
    }
    var valid:Bool {
        let values=GameKey.allCases.compactMap{self[$0]}
        return camera.valid && (20...160).contains(angularSpeed) && (10...80).contains(walkSpeed) &&
            unbound.allSatisfy{GameKey(rawValue:$0) != nil} && custom.keys.allSatisfy{GameKey(rawValue:$0) != nil} &&
            Set(custom.keys).isDisjoint(with:unbound) && values.allSatisfy(\.supported) && Set(values).count==values.count
    }
}

