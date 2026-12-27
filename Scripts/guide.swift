// Build a portable offline guide from the release driver's Metal / AppKit
// captures. Each panel uses the full frame, including small type and the HUD.
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct GuideError: Error, CustomStringConvertible {
    var description:String
    init(_ detail:String){description=detail}
}
struct Card:Encodable {
    let name:String
    let path:String
    let note:String
    let image:String
}
struct Chapter:Encodable {
    let name:String
    let cards:[Card]
}

typealias Selection = (String,String,String,String)
let start:[Selection] = [
    ("home","从桤木市出发","主菜单  /  开始游戏","第一次进入可以直接游览桤木市。已有存档时，主按钮会显示最近修改的城市。按 ⇧⌘M 回到主菜单，城市会暂停，返回时恢复先前的速度。"),
    ("city-tours","打开一座试玩城市","主菜单  /  探索城市  /  城市巡游","切到「城市巡游」。想看早高峰就选南岸，想试航空运营就选临海空港。这里每次打开一份全新的城市。继续上次进度，请从「载入城市」选对应的 Trial 存档。"),
    ("settings","保存你的进度","设置  /  通用","从 ⌘, 进入设置，可调整自动存档间隔和界面语言。普通城市共用一个自动存档。用 ⌘S 分别保存准备长期经营的城市。"),
    ("display","让画面适合这台 Mac","设置  /  画面","按需要选原生分辨率、MetalFX 和帧率上限。开启「减少菜单动态效果」可减少菜单切换时的缩放与位移。"),
    ("preview-model","在放置前检查模型","创意工坊  /  海岸生活  /  Beacon","空库时点安装示例包。点击眼睛检查模型尺寸和几何信息，点击使用进入摆放工具。示例包已包含模型，离线即可使用。"),
    ("preview-blueprint","摆一座小庭院","创意工坊  /  海岸生活  /  Courtyard","先看树和灯的布局，再进入城市选择空地。单击提交摆放，按 ⌘Z 撤销。已放置的模型会随城市一起保存。")
]
let pick:[(String,[Selection])] = [
    ("上学路", [
        ("Scenes/Southbank/morning","早上七点的南岸","南岸 · 上学路  /  收藏视角 4","开局先别按空格。点城市名旁的下拉箭头，选「跳转到收藏视角 → 4 · 上学路」。放大看校服和滑板车，再按空格让学生出发。"),
        ("Interface/Street/clock","一天有多长","顶部时间  /  一天有多长","默认 1× 用 48 分钟度过一天。试着切到慢游街区，车速和信号配时不受昼夜速度影响。"),
        ("Scenes/Walk/family","一起去散步","人行道  /  近距离观察","三人同行时孩子走在中间。观察走路时的步幅、肩臂和手掌接触，留意身高不同的家庭成员。"),
        ("Scenes/Walk/pushchair-profile","推婴儿车出行","居住区  /  人行道","靠近住宅和公园找接送幼儿的家长。推车时手臂会随握把位置变化，幼儿与家长共同行动。"),
        ("Scenes/Walk/cane","拄杖的老人","人行道  /  近距离观察","留意老人重心前倾、落杖和迈步的先后顺序。走路较慢的居民可以在过街灯转红后走完斑马线。"),
        ("Scenes/Walk/bicycle-profile","脚踏与车轮","街道  /  非机动车道","从侧面看自行车的轮组、曲柄和踏板。骑手姿势与电动车、摩托车和站立式滑板车分别建模。"),
        ("Scenes/Walk/e-bike-profile","电动两轮车","街道  /  非机动车道","可通行的非机动车道为电动两轮车提供空间。楼上存放由全市或分区的两轮车政策管理。"),
        ("Scenes/Walk/courier-moto","配送摩托车","商业区  /  配送出行","留意车身、载物箱和骑手的装备。摩托车适用机动车通行规则，禁摩和电动车上楼可以分别设置。")
    ]),
    ("学校与教育", [
        ("Interface/Street/school-shelf","选择一所学校","建筑  /  基础教育","选择幼儿园、小学、初中或高中，再按规模和学位选资产。一个地址可以包含多栋楼。想逐栋组合高等院校，请进入园区工具。"),
        ("Scenes/Southbank/nursery","幼儿园","南岸 · 上学路  /  收藏视角 6","幼儿园有一栋主体。选中建筑检查可用学位、教职工与道路接入，工作日早晚可以留意接送。"),
        ("Scenes/Southbank/primary","小学","南岸 · 上学路  /  收藏视角 2","教学楼、运动场和校门按一个校址管理。学校每天早上 6 时重新分配学位。"),
        ("Scenes/Southbank/junior","初中","南岸 · 上学路  /  收藏视角 7","看看操场和教学楼之间的通道。学校通学服务与道路连通性相关，过街和绕行都会影响出行。"),
        ("Scenes/Southbank/secondary","高中","南岸 · 上学路  /  收藏视角 3","选中校舍，对照招生人数和当日上下学时间。工作日高中放学晚于小学和初中。"),
        ("Interface/Information/lens-primary","查找学位缺口","图层  /  教育覆盖  /  小学","分别查看四个学段的服务。核对学校的可用学位、录取和通学距离。大学在全市范围服务。"),
        ("Interface/Information/lens-attainment","居民受教育程度","图层  /  学历分布","查看居民已取得的学历。受教育程度会影响共享单车线外停放、机动车违停和应急车道占用的概率。")
    ]),
    ("共享单车", [
        ("Scenes/Southbank/hire","无桩停车区","南岸 · 上学路  /  收藏视角 1","南岸有 10 处停车区，开局有 57 辆车。停在这里的车可能已经被预约，面板会分别显示停放量和可借量。"),
        ("Interface/Street/cycle-tool","先选停车区规模","公交  /  共享单车","从 6、10、16 个标线位中选择。可以先在住宅旁划一处，再在学校、商业区或车站附近补另一处。"),
        ("Interface/Street/cycle-hover","贴着道路预览","共享单车  /  移动指针","靠近路缘查看标线、可容纳数量和建设费。空间不足时会尝试缩短或改变朝向，注意避开车道和出入口。"),
        ("Interface/Street/cycle-placed","检查停车区","共享单车  /  落位后点选","试着撤销、重做，再调整道路宽度。改建后空间不足的停车区会暂停服务，重新满足净空后才可使用。"),
        ("Scenes/Walk/shared-profile","从预约到归还","共享单车  /  街道观察","居民步行取车，骑到另一个停车区，再步行到目的地。个别归还会停到标线外，仍会避开行车路面。"),
        ("Interface/Street/cycle-law","治理和上楼限制","政策与准入  /  两轮车","加强治理增加整理费并减少线外停车，全面禁用会影响幸福感。允许电动车上楼会轻微影响安全感，限制上楼则增加管理费。")
    ]),
    ("交通执法", [
        ("Scenes/Automatic/protected-through","直行和左转分灯","交通  /  选择路口  /  信号配时","车道布局决定灯头。留意不同方向的箭头和红灯。打开相位设置可以调整放行方式、绿灯、黄灯和清空间隔。"),
        ("Scenes/Automatic/crossing-during-green","行人先走完","信号配时  /  行人放行","自动方案会按横穿距离给行人留出清空时间。启用行人放行后可单独调绿灯秒数。转弯车仍需避让在斑马线上的人。"),
        ("Interface/Street/motor-law","分开管理摩托车","政策与准入  /  交通","切换全市与分区，核对通行限制。需要管理电动两轮车上楼或共享单车时，切到「两轮车」。"),
        ("Scenes/Southbank/traffic-monitor","路侧监控","道路  /  路侧设备","增设监控后靠近路口查看设备。道路断面和空间会影响安装位置，有效覆盖会影响违停和占用应急车道的查处。"),
        ("Interface/Street/patrol","探头与空中巡逻","政策与准入  /  执法","观察设备数量、巡逻架次和支出。无人机还需要有在岗人员和可用机型的警务站，天气与航程也会影响出勤。"),
        ("Interface/Street/city-finance","罚款怎样入账","市政大厅  /  收入","分别查看税收、通行停车、公共服务与罚没收入。查到违规后以实际收缴入账。留意日折算数字与最近 24 小时实收的区别。")
    ]),
    ("医保与治理", [
        ("Interface/Street/care-finance","三方怎样分摊","政策与准入  /  公共服务  /  医疗保险","画面演示自定义比例。试着锁定一方再调整另一方，三项合计保持 100%。无缴费雇主时保费和报销一起降低，政府只为公务员代缴单位份额。"),
        ("Interface/Street/care-override","分区单独设置","政策与准入  /  分区政策  /  公共服务","可以沿用全市设置，或单独启用医保并调整三方比例。展开医保收支，观察收取保费、报销与结余。"),
        ("Interface/Street/resident-summary","居民体感","市政大厅  /  居民体感","分别查看获得感、幸福感和安全感。降低企业税率或医保单位份额时，也要关注居民获得感。"),
        ("Interface/Street/business-burden","企业负担","市政大厅  /  营商环境","把企业税率与医保单位份额一起看。人才引进能带动迁入，也会增加财政支出。"),
        ("Scenes/Southbank/courthouse","全市共用的法院","南岸 · 上学路  /  收藏视角 8","法院按全市审理能力和积案发挥作用。可以增加法院或公共法律服务中心，再观察积案变化。"),
        ("Interface/Street/business","法治水平","市政大厅  /  营商环境  /  法治水平","法院为全市服务，警务覆盖则按实际服务地区计算。查看诉前调解、累计裁判和待审案件，结合警务图层查找薄弱地区。")
    ])
]

let preview:[(String,[Selection])] = [
    ("六向立交", [
        ("explore","从建设试玩开始","主菜单  /  探索城市  /  建设试玩","点卡片直接打开场景。每个场景单独自动存档，刚进入时暂停，按空格开始。想继续自己的改动，请在「载入城市」打开对应的 Trial 文件。"),
        ("hub-preview","把三条大道接成立交","⌘O  /  01-Junction.fel  /  H","点选正中的交点，切到涡轮式。用金色编号指定主线，沿青色箭头读车流，白色弧线是地面联络路。拖动虚线圈上的方块缩小用地，观察小客车可达方向、净空和造价。"),
        ("hub-built","从空中检查八条匝道","02-Turbine.fel  /  俯视","两条地面联络路把斜向支路接到匝道前后。这里 6 个进口各通往另外 5 个出口，共 30 个方向。按 H 再选中心可以调整方案，已经抬高的桥面保留原有标高。"),
        ("hub-profile","从桥下检查交叉关系","02-Turbine.fel  /  收藏视角 2","从城市名旁的下拉菜单选收藏视角。用上下方向键调整俯仰，沿匝道看分流口和跨线支撑。读档后继续模拟可看 90 辆车通过，车流结束后可重新读档。"),
        ("hub-diamond","在坡地用四条匝道","⌘O  /  08-Diamond.fel  /  H","点桥面和大道的交点。菱形立交用四条匝道和两个信号路口接通十二个方向。拖动边界时看可达方向，换成其他方案后可用右键退一步。"),
        ("hub-diamond-foot","走过匝道口","08-Diamond.fel  /  收藏视角 2","沿着人行道看斑马线和信号灯。行人可以过街，不能顺着匝道登上快速路。想看车流时重新读档，36 辆车各跑一趟。"),
        ("hub-diamond-section","只拓宽立交衔接段","道路  /  替换  /  衔接段","选择六车道，保留纵断面，在高架层单击主路。两端仍是四车道，四条匝道随新断面移动。选中范围内若有无法避让的建筑或桥墩，请先处理冲突。"),
        ("profile-edit","逐点指定桥隧标高","道路  /  手工纵断面","每次放点前选择结构，Page Up 和 Page Down 调整高程。端点吸附既有道路时沿用接入高度。预览冲突时先拉长引坡，再用 Return 确认。"),
        ("profile-bank","给高差留出边坡","道路  /  手工纵断面","护坡和挡墙适合干地上的填挖方。在山体附近旋转镜头看侧面，桥面若穿入山体，试着抬高或切成隧道。"),
        ("range-preview","只扩宽中间一段","道路  /  替换  /  自选两点","单击按节点取段，或沿同一路线指定两个端点。切换地面和高架，检查预览高程与退让建筑，再确认升级。")
    ]),
    ("车道与信号", [
        ("access-brt","让应急车借道","03-BRT.fel  /  8  /  通行权","橙色覆盖相邻节点之间的路段。直接点选某一行的车型图标，红色斜线表示禁行。再点邻段核对。图中测试路段长 228 米，存档里的路段长度取决于两端节点。"),
        ("access-section","沿用刚才的 228 米选区","交通  /  分段限行","切换面板后仍选中同一车道。这里把本段限速设为每小时 55 公里，保留应急车许可。只改本段时，用「当前区段」里的开关。收费、潮汐和整条道路的限速另收在「整条」中。"),
        ("access-builder","定制整幅路面","道路  /  横断面","先选原型，再拖动车道改顺序或从下方拖入新设施。选车道可换铺装颜色。要设 BRT 车站，请让站台带紧挨专用车道。"),
        ("pocket","等在第二条停止线","试玩地图  /  潮汐车道与左转待转","观察直行放行后进入待转区的车辆。受保护的转向相位开放时，车辆才会越过第二道停止线。"),
        ("reversed","跟着潮汐指示器看换向","交通  /  分段限行  /  整条","看同一条车道的开闭和箭头。换向前先清空原方向的车辆，再放行逆向来车。"),
        ("guide","转向标志跟着车道变","交通  /  车道连接","把镜头放在来车一侧核对上方导向牌和地面箭头。右转可按路口设置，自动分配需要同向至少三条普通车道。")
    ]),
    ("公共交通", [
        ("brt-surface","在地面站上下车","03-BRT.fel  /  T","查看专用道与站台带的位置。在远离路口、坡度平缓的路段补站，连续两站间隔至少 65 米。"),
        ("brt-deck","把快线引到城市上空","04-SkyBRT.fel  /  高架 BRT","放大看上下两层道路、站台和步行落点。设站受下层道路和落地空间限制。要改通行权，先切换到高架层。"),
        ("brt-platform","等下一班车","公交  /  站台客流","到站先下后上。每个班次有自己的剩余容量，满载时等后续班次。想看稳定的上下客，需要有居民和目的地。"),
        ("stop-shelter","找一处普通公交站","公交  /  公交车","看站牌、候车棚与路缘。道路改造后可检查停靠条件，受影响的站点可以单独调整。"),
        ("city-tours","切换到城市巡游","探索城市  /  城市巡游","选择「三线换乘与高铁」看铁路，或去南岸看学生如何上学和换乘。这些地图与建设试玩分开存档。"),
        ("rail-350","延伸到外部城市","三线换乘与高铁  /  新建高铁专线","试着选择 350 km/h 车型，设两个站并检查两端的外联方向。坡度或曲线半径不足时，给线路留出更长的引入段。"),
        ("rail-services","按客流调班次","公交  /  轨道交通  /  运营","比较时刻表、列车编组和载客上限。提高高峰发车密度会增加运营成本。已售票的末班车会完成剩余行程。")
    ]),
    ("街区与步行", [
        ("street","沿街看路面与车流","06-Street.fel  /  收藏视角 1","在暂停时查看窗面反光、沥青、行道树和路边停车，再用 F 站到人行道上。"),
        ("arcade","从店面看街道","06-Street.fel  /  F","用 WASD 走动，左右方向键转向。看看店招、檐下橱窗与出入口。再次按 F 返回编辑前的视角。"),
        ("night","等到入夜","镜头  /  太阳与时钟","让太阳跟随时钟，比较傍晚和白天的玻璃、店内照明与车灯。按 G 可以在街面和屋顶间自由移动。"),
        ("court-zone","一键识别封闭街坊","Z  /  住宅  /  中式小区","选点选街坊自动划区，再点地面道路围出的内部。高架跨越或隧道穿过时，街坊不会被切成两块。"),
        ("court-built","查看住宅组团","05-Courts.fel  /  收藏视角 1","宅地根据规模组合住宅楼、院内环道和车库。选沿街街区可以改用独立临街开发。"),
        ("court-gate","看门厅和车库入口","05-Courts.fel  /  收藏视角 2","把视角移到门前，比较人行通道与车库坡道的落点。道路外扩时先在原地寻找退让空间。")
    ]),
    ("经营与政策", [
        ("lens-price","比较两处地价","I  /  地价","在图上点选一处地块，观察区位和周围服务对估值的影响。再选远离干道的地块作对照。"),
        ("lens-geology","寻找原料产地","I  /  资源","用地质信息找矿藏和农业用地。检查货运连接，让原料能送到加工厂和仓库。"),
        ("works-ledger","核算投入与产出","建筑  /  工厂  /  产业链","点投产后的工厂，对照原料、库存、消耗、成品和利润。下游缺货时先检查上游供应。"),
        ("works-retrofit","为现有工厂改造工艺","建筑  /  生产设备","比较一次性改造支出与日常成本、污染和产量。已有传统工厂也能换设备。"),
        ("policy-hail","允许外地司机接单","C  /  网约车","比较高峰和偏远地区的等车、加价和可接单车辆。外地运力也会分走本地司机收入，所得税与消费税可能向不同方向变化。"),
        ("policy-screen","开启地铁安检","C  /  地铁安检","在有地铁站的城市启用。关注新增岗位、安检支出和可派出的警力。经营数据需要在恢复模拟后观察。")
    ]),
    ("机场", [
        ("field-offer","给四条跑道找一片净空","P  /  园区  /  机场总图  /  四跑道枢纽","点勘测空地，也可以指定中心和朝向。先比较整地量与报价，必要时更换选址。"),
        ("field-runways","看四跑道全场","07-Airport.fel  /  收藏视角 2","全场分四条运行带，112 个机位分布在两排航站区两侧。保留出入道路并接入城市干道。"),
        ("field-flow","分配机型和航班","P  /  园区  /  运营管理","各机位受滑行连接、跑道长度和机型限制。观察客货流量和周转，错开航班起降高峰。"),
        ("field-terminal","从航站楼前出发","07-Airport.fel  /  收藏视角 4","查看建筑模块和道路接口。可以继续手动扩建小型项目，或在新地图从双跑道方案开始。")
    ]),
    ("个性化", [
        ("shortcuts","设置常用快捷键","⌘,  /  快捷键","按动作类别找到需要更改的按键，可单独调整步行速度、视角转速和俯仰方向。"),
        ("reassign","处理按键冲突","设置  /  快捷键","已有按键被占用时可交换或取消。编辑文字时，普通输入不会触发地图操作。"),
        ("kit-proposal","预览社区预设","⇧⌘I  /  创意工坊","打开 CityKit.felpack。先检查预设会改变的工具和政策，再应用到当前方案。"),
        ("kit-building","安放社区建筑","创意工坊  /  建筑资产","把模型放到可用地块，检查外观并另存。场景保留已放置的模型数据。")
    ])
]

func frame(_ url:URL,menu:Bool=false) throws -> String {
    guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),CGImageSourceGetCount(src)==1,
          let image=CGImageSourceCreateImageAtIndex(src,0,nil),
          image.width >= (menu ? 1000:1800),image.height >= (menu ? 700:1000)
    else{throw GuideError("Missing or invalid game capture \(url.path)")}
    let data=NSMutableData()
    guard let dest=CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil)
    else{throw GuideError("JPEG writer")}
    CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:(image.width>2600 ? 0.813:0.774)] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else{throw GuideError(url.path)}
    return "data:image/jpeg;base64,"+(data as Data).base64EncodedString()
}
do {
    guard (3...4).contains(CommandLine.arguments.count) else{throw GuideError("Usage: swift Scripts/guide.swift capture-directory output.html [menu-directory|--playtest]")}
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let target=URL(fileURLWithPath:CommandLine.arguments[2])
    let page=try String(contentsOfFile:"Scripts/guide.html",encoding:.utf8)
    var chapters=[Chapter]()
    let playtest = CommandLine.arguments.last=="--playtest"
    if CommandLine.arguments.count==4 && !playtest {
        let menu=URL(fileURLWithPath:CommandLine.arguments[3],isDirectory:true)
        let cards=try start.map { file,name,path,note in
            let photo=try frame(menu.appendingPathComponent(file+".png"),menu:true)
            return Card(name:name,path:path,note:note,image:photo)
        }
        chapters.append(Chapter(name:"开始游戏",cards:cards))
    }
    for (title,choices) in (playtest ? preview:pick) {
        var cards=[Card]()
        for (file,name,path,note) in choices {
            let photo=try autoreleasepool {try frame(root.appendingPathComponent(file+".png"),menu:["shortcuts","reassign","explore","city-tours"].contains(file))}
            cards.append(Card(name:name,path:path,note:note,image:photo))
        }
        chapters.append(Chapter(name:title,cards:cards))
    }
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.withoutEscapingSlashes,.sortedKeys]
    guard page.contains("{{GALLERY}}"),let data=String(data:try encoder.encode(chapters),encoding:.utf8),!data.contains("</script") else{throw GuideError("Invalid gallery data")}
    let config=try String(contentsOfFile:"Scripts/version.conf",encoding:.utf8)
    guard let line=config.split(separator:"\n").first(where:{$0.hasPrefix("version=")}),
          let number=line.split(separator:"=").last,number.allSatisfy({$0.isNumber || $0=="."})
    else{throw GuideError("Invalid version.conf")}
    let mark=try Data(contentsOf:URL(fileURLWithPath:"Sources/Felicity/Resources/FeliCity.svg"))
    let html=page.replacingOccurrences(of:"{{CHAPTERS}}",with:String(chapters.count))
        .replacingOccurrences(of:"{{MARK}}",with:"data:image/svg+xml;base64,"+mark.base64EncodedString())
        .replacingOccurrences(of:"{{VERSION}}",with:String(number))
        .replacingOccurrences(of:"{{GALLERY}}",with:data)
    try html.write(to:target,atomically:true,encoding:.utf8)
    print("Guide • \(chapters.count) chapters • \(chapters.reduce(0){$0+$1.cards.count}) native frames • \(html.utf8.count) bytes")
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
